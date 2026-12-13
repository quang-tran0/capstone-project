/* TPU runner for the KV260, bare metal on A53 core 0.
 *
 *   1. Self-test: random GEMM jobs of several shapes, packed and checked against the C
 *      reference of the job (bit exact), result on the UART (/dev/ttyUSB1, 115200). With a
 *      bitstream that has the operator engine (VERSION >= 0x0002_0000), also random operator
 *      jobs checked against ops.c (op_job.c).
 *   2. Mailbox loop: runs the jobs the host submits over JTAG (sw/include/mailbox.h), or
 *      embeds whole sentences: integer operators on the PS, GEMM jobs on the PL (minilm.c).
 *
 * Build: make -C sw. Load and run: sw/scripts/run_jtag.tcl.
 */
#include <stdint.h>

#include "axi_dma.h"
#include "board.h"
#include "cache.h"
#include "gemm_cpu.h"
#include "gemm_job.h"
#include "mailbox.h"
#include "minilm.h"
#include "op_job.h"
#include "console.h"
#include "tokenizer.h"
#include "tpu.h"
#include "uart.h"

/* ---------------- timer ---------------- */

void timer_init(void) {
    reg_write(SCNTRS_BASE + SCNTRS_FREQ, TIMESTAMP_CLOCK_HZ);
    reg_write(SCNTRS_BASE + SCNTRS_CNTCR, 1u);
    uint64_t el;
    __asm__ volatile("mrs %0, CurrentEL" : "=r"(el));
    if (((el >> 2) & 3u) == 3u) {
        __asm__ volatile("msr cntfrq_el0, %0; isb" : : "r"((uint64_t)TIMESTAMP_CLOCK_HZ));
    }
}

/* ---------------- self-test ---------------- */

static uint64_t rng_state = 0x9E3779B97F4A7C15ull;

static uint32_t rng(void) {
    rng_state ^= rng_state << 13;
    rng_state ^= rng_state >> 7;
    rng_state ^= rng_state << 17;
    return (uint32_t)(rng_state >> 32);
}

static int32_t rng_range(int32_t lo, int32_t hi) {
    return lo + (int32_t)(rng() % (uint32_t)(hi - lo + 1));
}

/* Self-test buffers in DDR (uncached). */
#define ST_MAX_M 128u
#define ST_MAX_K 256u
#define ST_MAX_N 64u

struct selftest_mem {
    int8_t   a[ST_MAX_M * ST_MAX_K];
    int8_t   b[ST_MAX_K * ST_MAX_N];
    uint32_t m_row[ST_MAX_M];
    int8_t   s_row[ST_MAX_M];
    uint8_t  m_col[ST_MAX_N];
    uint8_t  n_col[ST_MAX_N];
    int32_t  bias[ST_MAX_N];
    int32_t  expect[ST_MAX_M * ST_MAX_N];
    /* The DMA has no realignment engine: buffers must be aligned to the 16-byte beat. */
    uint8_t in[ST_MAX_M / 16 * (64 + ST_MAX_K * 16) + ST_MAX_N / 16 * (96 + ST_MAX_K * 16)]
        __attribute__((aligned(64)));
    uint8_t out[ST_MAX_M / 16 * ST_MAX_N / 16 * 1024] __attribute__((aligned(64)));
};

static uint32_t selftest_one(uint32_t m, uint32_t k, uint32_t n) {
    struct selftest_mem *s = (struct selftest_mem *)SCRATCH_ADDR;

    /* Field ranges of the Q/K/V product on real data (spec, table "Job field values"). */
    for (uint32_t i = 0; i < m * k; i++) {
        s->a[i] = (int8_t)rng_range(-127, 127);
    }
    for (uint32_t i = 0; i < k * n; i++) {
        s->b[i] = (int8_t)rng_range(-127, 127);
    }
    for (uint32_t i = 0; i < m; i++) {
        s->m_row[i] = (uint32_t)rng_range(64, 127);
        s->s_row[i] = (int8_t)rng_range(-6, -3);
    }
    for (uint32_t j = 0; j < n; j++) {
        s->m_col[j] = (uint8_t)rng_range(64, 127);
        s->n_col[j] = (uint8_t)rng_range(15, 18);
        s->bias[j]  = rng_range(-(1 << 20), 1 << 20);
    }
    struct job_fields f = {m, k, n, s->a, s->b, s->m_row, s->s_row, s->m_col, s->n_col, s->bias};

    uint32_t        ovf = job_reference(&f, s->expect);
    uint32_t        mt = (m + 15) / 16, nt = (n + 15) / 16;
    struct job_desc job = {0};
    job.dim_k           = k;
    job.dim_mt          = mt;
    job.dim_nt          = nt;
    job.batch           = 1;
    job.in_addr         = (uint32_t)(uintptr_t)s->in;
    job.in_len          = job_pack(&f, s->in);
    job.out_addr        = (uint32_t)(uintptr_t)s->out;
    job.out_len         = job_out_bytes(mt, nt, 1);

    uart_puts("  M=");
    uart_putdec(m);
    uart_puts(" K=");
    uart_putdec(k);
    uart_puts(" N=");
    uart_putdec(n);

    enum job_err err        = job_run(&job);
    uint32_t     mismatches = 0;
    if (err == JOB_OK) {
        for (uint32_t i = 0; i < m; i++) {
            for (uint32_t j = 0; j < n; j++) {
                int32_t got = job_result(s->out, mt, i, j);
                if (got != s->expect[i * n + j]) {
                    if (mismatches < 4) {
                        uart_puts("\n    C[");
                        uart_putdec(i);
                        uart_puts("][");
                        uart_putdec(j);
                        uart_puts("] = ");
                        uart_putdec(got);
                        uart_puts(", expected ");
                        uart_putdec(s->expect[i * n + j]);
                    }
                    mismatches++;
                }
            }
        }
    }
    uart_puts(" cycles=");
    uart_putdec(job.cycles);
    if (err != JOB_OK) {
        uart_puts(" ERROR err=");
        uart_putdec(err);
        uart_puts(" status=");
        uart_puthex(job.status, 2);
        uart_puts(" mm2s_sr=");
        uart_puthex(dma_status(DMA_MM2S), 8);
        uart_puts(" s2mm_sr=");
        uart_puthex(dma_status(DMA_S2MM), 8);
        uart_puts("\n");
        return 1;
    }
    if (mismatches || ovf || (job.status & TPU_STATUS_OVERFLOW)) {
        uart_puts(" FAIL mismatches=");
        uart_putdec(mismatches);
        uart_puts("\n");
        return 1;
    }
    uart_puts(" ok\n");
    return 0;
}

static uint32_t selftest(void) {
    static const uint16_t shapes[][3] = {
        {16, 16, 16},  {16, 1, 16},    {32, 48, 32}, {37, 100, 50},
        {128, 64, 16}, {128, 256, 64}, {5, 7, 3},
    };
    uint32_t failed = 0;
    uart_puts("Self-test:\n");
    for (uint32_t t = 0; t < sizeof shapes / sizeof shapes[0]; t++) {
        failed += selftest_one(shapes[t][0], shapes[t][1], shapes[t][2]);
    }
    uart_puts(failed ? "Self-test FAILED\n" : "Self-test PASSED\n");
    return failed;
}

/* ---------------- platform hooks of minilm.c ---------------- */

uint64_t plat_ticks(void) {
    return timer_ticks();
}

void *plat_ptr(uint32_t addr) {
    return (void *)(uintptr_t)addr;
}

uint32_t plat_addr(const void *ptr) {
    return (uint32_t)(uintptr_t)ptr;
}

static int cpu_gemm;

void plat_set_cpu_gemm(int on) {
    cpu_gemm = on;
}

int plat_cpu_gemm(void) {
    return cpu_gemm;
}

enum job_err plat_gemm(struct job_desc *job) {
    return cpu_gemm ? gemm_cpu(job) : job_run(job);
}

/* ---------------- mailbox ---------------- */

static int model_ready;

/* 0 when every segment of the image matches the checksum of its header. */
static int image_check(void) {
    const struct image_header *h = (const struct image_header *)IMAGE_HEADER_ADDR;
    if (h->magic != IMAGE_MAGIC || h->n_segments > IMAGE_MAX_SEGMENTS) {
        return -1;
    }
    uint64_t sum = 0, index = 0;
    for (uint32_t s = 0; s < h->n_segments; s++) {
        const uint64_t *w     = (const uint64_t *)(uintptr_t)h->segment[s][0];
        uint32_t        len   = h->segment[s][1];
        uint32_t        whole = len / 8;
        for (uint32_t i = 0; i < whole; i++, index++) {
            sum += w[i] * (2 * index + 1);
        }
        if (len % 8) {
            uint64_t       last = 0;
            const uint8_t *b    = (const uint8_t *)&w[whole];
            for (uint32_t i = 0; i < len % 8; i++) {
                last |= (uint64_t)b[i] << (8 * i);
            }
            sum += last * (2 * index + 1);
            index++;
        }
    }
    return sum == h->checksum ? 0 : -1;
}

/* The model is required; the tokenizer only for the console (rag_demo.py sends token ids). */
static void do_sync(volatile struct mailbox *mb) {
    dcache_flush_all();
    model_ready = 0;
    console_ready(0);
    if (image_check() != 0) {
        mb->done = (uint32_t)-20;
        uart_puts("Model image checksum mismatch: the host writes it again\n");
        return;
    }
    int r       = ml_init((const struct model_desc *)MODEL_DESC_ADDR);
    model_ready = r == 0;
    mb->done    = (uint32_t)r;
    int tok     = model_ready && tok_init((const struct tok_desc *)TOK_DESC_ADDR) == 0;
    console_ready(tok);
    uart_puts(!model_ready ? "Model description not valid\n"
              : tok        ? "Model and tokenizer ready\n"
                           : "Model ready (no tokenizer: console disabled)\n");
}

static void do_index(volatile struct mailbox *mb) {
    /* the host just wrote the texts: drop any cached copy (CMD_SYNC flushed it before) */
    dcache_inval_range((const void *)(uintptr_t)DB_TEXT_ADDR, DB_TEXT_SIZE);
    uart_puts("Indexing the database ...\n");
    int r      = console_index(1);
    mb->done   = r > 0 ? (uint32_t)r : 0;
    mb->failed = r < 0 ? (uint32_t)-r : 0;
    uart_puts("Ready. Type a question, or :help\nminilm> ");
}

static void do_embed(volatile struct mailbox *mb) {
    struct embed_result *res = (struct embed_result *)RESULT_ADDR;
    if (!model_ready) {
        res->status = 102;
    }
    else {
        const struct embed_cmd *cmd = (const struct embed_cmd *)CMD_ADDR;
        int                     old = plat_cpu_gemm();
        plat_set_cpu_gemm(cmd->cpu_gemm != 0);
        ml_embed(cmd, res);
        plat_set_cpu_gemm(old);
    }
    res->timer_hz = (uint32_t)timer_freq();
    mb->failed    = res->status;
}

static void serve(volatile struct mailbox *mb) {
    uart_puts("Waiting for jobs at mailbox ");
    uart_puthex(MAILBOX_ADDR, 8);
    uart_puts("\n");
    for (;;) {
        uint32_t seq = mb->seq;
        if (seq == mb->ack) {
            mb->heartbeat = mb->heartbeat + 1;
            console_poll();
            continue;
        }
        if (mb->cmd == CMD_SYNC || mb->cmd == CMD_EMBED || mb->cmd == CMD_INDEX) {
            if (mb->cmd == CMD_SYNC) {
                do_sync(mb);
            }
            else if (mb->cmd == CMD_INDEX) {
                do_index(mb);
            }
            else {
                do_embed(mb);
            }
            mb->ack = seq;
            continue;
        }
        uint32_t         n      = mb->njobs;
        struct job_desc *jobs   = (struct job_desc *)(uintptr_t)mb->jobs_addr;
        uint64_t         cycles = 0;
        uint64_t         t0     = timer_ticks();
        uint32_t         done = 0, failed = 0;
        for (uint32_t i = 0; i < n; i++) {
            enum job_err err = job_run(&jobs[i]);
            cycles += jobs[i].cycles;
            if (err != JOB_OK) {
                failed = i + 1;
                break;
            }
            done++;
        }
        uint64_t ticks = timer_ticks() - t0;
        mb->done       = done;
        mb->failed     = failed;
        mb->cycles_lo  = (uint32_t)cycles;
        mb->cycles_hi  = (uint32_t)(cycles >> 32);
        mb->ticks_lo   = (uint32_t)ticks;
        mb->ticks_hi   = (uint32_t)(ticks >> 32);
        uart_puts("Batch ");
        uart_putdec(seq);
        uart_puts(": ");
        uart_putdec(done);
        uart_puts("/");
        uart_putdec(n);
        uart_puts(" jobs, ");
        uart_putdec((int64_t)cycles);
        uart_puts(" PL cycles");
        if (failed) {
            uart_puts(", job ");
            uart_putdec(failed - 1);
            uart_puts(" failed err=");
            uart_putdec(jobs[failed - 1].err);
        }
        uart_puts("\n");
        mb->ack = seq;
    }
}

int main(void) {
    volatile struct mailbox *mb = (volatile struct mailbox *)MAILBOX_ADDR;
    mb->magic                   = 0;

    timer_init();
    int el = mmu_init();
    uart_init();
    uart_puts("\n==== KV260 TPU runner ====\n");
    uart_puts(el == 3 ? "EL3, MMU and caches on\n" : "not at EL3: MMU and caches off\n");
    uint32_t version = tpu_version();
    uart_puts("tpu VERSION ");
    uart_puthex(version, 8);
    uart_puts(", timer ");
    uart_putdec((int64_t)timer_freq());
    uart_puts(" Hz\n");

    dma_reset();
    tpu_soft_reset();

    uint32_t failed    = selftest();
    uint32_t op_failed = version >= TPU_VERSION_OPS ? op_selftest() : 0xFFFFFFFFu;

    mb->version    = version;
    mb->selftest    = failed;
    mb->op_selftest = op_failed;
    mb->timer_freq = (uint32_t)timer_freq();
    mb->ack        = mb->seq;
    mb->cmd        = CMD_JOBS;
    mb->magic      = MAILBOX_MAGIC;
    serve(mb);
    return 0;
}
