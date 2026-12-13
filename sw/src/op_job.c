#include "op_job.h"
#include "axi_dma.h"
#include "board.h"
#include "cache.h"
#include "op_luts.h"
#include "ops.h"
#include "uart.h"

/* ---------------- runner ---------------- */

static enum job_err op_fail(struct op_desc *job, enum job_err err) {
    job->err      = err;
    job->status   = tpu_status();
    job->cycles   = tpu_cycles();
    job->received = 0;
    dma_reset();
    tpu_soft_reset();
    return err;
}

enum job_err op_run(struct op_desc *job) {
    uint64_t t0      = timer_ticks();
    uint64_t timeout = timer_freq(); /* 1 s per step */
    uint32_t len_max = job->op == TPU_OP_LAYERNORM ? OP_LN_LEN_MAX : OP_LEN_MAX;

    if (job->op < TPU_OP_QUANT || job->op > TPU_OP_GELU || job->len == 0 || job->len > len_max ||
        job->rows == 0 || job->rows > OP_ROWS_MAX ||
        job->in_len != op_in_bytes(job->op, job->len, job->rows) ||
        job->in_len > DMA_MAX_LENGTH || job->out_len > DMA_MAX_LENGTH ||
        job->out_len < op_out_bytes(job->op, job->len, job->rows)) {
        job->err = JOB_ERR_ARGS;
        return JOB_ERR_ARGS;
    }

    /* The DMA does not snoop the caches: write the input back, drop the result lines. */
    dcache_clean_range((const void *)(uintptr_t)job->in_addr, job->in_len);
    dcache_flush_range((const void *)(uintptr_t)job->out_addr, job->out_len);

    tpu_clear_status();
    tpu_start_op((enum tpu_op)job->op, job->len, job->rows);
    dma_start(DMA_S2MM, job->out_addr, job->out_len);
    dma_start(DMA_MM2S, job->in_addr, job->in_len);
    if (dma_wait(DMA_MM2S, timeout)) {
        return op_fail(job, JOB_ERR_MM2S);
    }
    if (dma_wait(DMA_S2MM, timeout)) {
        return op_fail(job, JOB_ERR_S2MM);
    }
    uint64_t end = timer_ticks() + timeout;
    while (!(tpu_status() & TPU_STATUS_DONE)) {
        if (timer_ticks() > end) {
            return op_fail(job, JOB_ERR_DONE);
        }
    }

    job->status   = tpu_status();
    job->cycles   = tpu_cycles();
    job->received = dma_s2mm_received();
    tpu_clear_status();
    dcache_inval_range((const void *)(uintptr_t)job->out_addr, job->out_len);
    job->ticks = (uint32_t)(timer_ticks() - t0);

    if (job->status & TPU_STATUS_PROTO_ERR) {
        job->err = JOB_ERR_PROTO;
    }
    else if (job->received != op_out_bytes(job->op, job->len, job->rows)) {
        job->err = JOB_ERR_SHORT;
    }
    else {
        job->err = JOB_OK;
    }
    return (enum job_err)job->err;
}

uint8_t *op_pack_rows(uint8_t *dst, const int32_t *x, uint32_t len, uint32_t rows, uint32_t ld) {
    for (uint32_t r = 0; r < rows; r++) {
        int32_t *w = (int32_t *)dst;
        for (uint32_t i = 0; i < 4u * op_row_beats(len); i++) {
            w[i] = i < len ? x[r * ld + i] : 0;
        }
        dst += 16u * op_row_beats(len);
    }
    return dst;
}

/* ---------------- self-test ---------------- */

static uint64_t op_rng_state = 0xD1B54A32D192ED03ull;

static uint32_t op_rng(void) {
    op_rng_state ^= op_rng_state << 13;
    op_rng_state ^= op_rng_state >> 7;
    op_rng_state ^= op_rng_state << 17;
    return (uint32_t)(op_rng_state >> 32);
}

/* Q.16 values with a random magnitude per row, |x| < 2**log2_max. */
static void op_random_row(int32_t *x, uint32_t len, uint32_t log2_max) {
    uint32_t bits = 1u + op_rng() % log2_max;
    int32_t  peak = (int32_t)((1u << bits) - 1u);
    for (uint32_t i = 0; i < len; i++) {
        x[i] = (int32_t)(op_rng() % (uint32_t)(2 * peak + 1)) - peak;
    }
    if (op_rng() % 8u == 0) { /* a constant row */
        for (uint32_t i = 1; i < len; i++) {
            x[i] = x[0];
        }
    }
}

#define OP_ST_ROWS 16u

struct op_selftest_mem {
    int32_t x[OP_ST_ROWS * OP_LEN_MAX];
    int32_t gamma[OP_LN_LEN_MAX], beta[OP_LN_LEN_MAX];
    int32_t ref[OP_ST_ROWS * OP_LEN_MAX];
    int8_t  codes[OP_LEN_MAX];
    uint8_t in[16u * (2u * OP_LN_LEN_MAX / 4u + OP_ST_ROWS * OP_LEN_MAX / 4u)]
        __attribute__((aligned(64)));
    uint8_t out[16u * OP_ST_ROWS * OP_LEN_MAX / 4u] __attribute__((aligned(64)));
};

static const struct luts op_st_luts = {rsqrt_rom, recip_rom, exp2_rom, phi_rom, recip_m_rom};

static const char *const op_names[] = {"GEMM", "QUANT", "LAYERNORM", "SOFTMAX", "GELU"};

/* Checks one output row against ops.c; returns the number of wrong values. */
static uint32_t op_check_row(struct op_selftest_mem *s, uint32_t op, uint32_t len, uint32_t r) {
    const struct luts *l   = &op_st_luts;
    const int32_t     *x   = s->x + r * len;
    const uint8_t     *row = op_out_row(s->out, op, len, r);
    const int32_t     *tr  = op_trailer(s->out, op, len, r);
    uint32_t           bad = 0;
    if (op == TPU_OP_QUANT) {
        struct scale sc = op_quantize(x, (int)len, 1, s->codes, l);
        for (uint32_t i = 0; i < len; i++) {
            bad += (int8_t)row[i] != s->codes[i];
        }
        bad += (uint32_t)tr[0] != sc.m;
        bad += tr[1] != sc.n;
    }
    else if (op == TPU_OP_SOFTMAX) {
        int64_t      total = op_softmax(x, (int)len, s->codes, l);
        struct scale inv   = op_recip((uint64_t)(127 * total), 15, l);
        for (uint32_t i = 0; i < len; i++) {
            bad += (int8_t)row[i] != s->codes[i];
        }
        bad += tr[0] != (int32_t)total;
        bad += (uint32_t)tr[1] != inv.m;
        bad += tr[2] != inv.n;
    }
    else if (op == TPU_OP_LAYERNORM) { /* ops.c: 384 values */
        op_layernorm(x, s->gamma, s->beta, s->ref, l);
        for (uint32_t i = 0; i < len; i++) {
            bad += ((const int32_t *)row)[i] != s->ref[i];
        }
    }
    else {
        for (uint32_t i = 0; i < len; i++) {
            bad += ((const int32_t *)row)[i] != op_gelu(x[i], l);
        }
    }
    return bad;
}

static uint32_t op_selftest_one(uint32_t op, uint32_t len, uint32_t rows) {
    struct op_selftest_mem *s = (struct op_selftest_mem *)(SCRATCH_ADDR + 0x01000000u);
    uint8_t                *p = s->in;

    for (uint32_t r = 0; r < rows; r++) {
        op_random_row(s->x + r * len, len, op == TPU_OP_QUANT ? 29u : 30u);
    }
    if (op == TPU_OP_LAYERNORM) {
        for (uint32_t i = 0; i < len; i++) {
            s->gamma[i] = (int32_t)(op_rng() % 262143u) - 131071; /* 18 bits, Q.10 */
            s->beta[i]  = (int32_t)(op_rng() % (1u << 20)) - (1 << 19);
        }
        p = op_pack_rows(p, s->gamma, len, 1, len);
        p = op_pack_rows(p, s->beta, len, 1, len);
    }
    p = op_pack_rows(p, s->x, len, rows, len);

    struct op_desc job = {0};
    job.op             = op;
    job.len            = len;
    job.rows           = rows;
    job.in_addr        = (uint32_t)(uintptr_t)s->in;
    job.in_len         = (uint32_t)(p - s->in);
    job.out_addr       = (uint32_t)(uintptr_t)s->out;
    job.out_len        = op_out_bytes(op, len, rows);

    uart_puts("  ");
    uart_puts(op_names[op]);
    uart_puts(" len=");
    uart_putdec(len);
    uart_puts(" rows=");
    uart_putdec(rows);

    enum job_err err = op_run(&job);
    uint32_t     bad = 0;
    if (err == JOB_OK) {
        for (uint32_t r = 0; r < rows; r++) {
            bad += op_check_row(s, op, len, r);
        }
    }
    uart_puts(" cycles=");
    uart_putdec(job.cycles);
    if (err != JOB_OK) {
        uart_puts(" ERROR err=");
        uart_putdec(err);
        uart_puts(" status=");
        uart_puthex(job.status, 2);
        uart_puts("\n");
        return 1;
    }
    if (bad || (job.status & TPU_STATUS_OVERFLOW)) {
        uart_puts(" FAIL mismatches=");
        uart_putdec(bad);
        uart_puts("\n");
        return 1;
    }
    uart_puts(" ok\n");
    return 0;
}

uint32_t op_selftest(void) {
    static const uint16_t cases[][3] = {
        {TPU_OP_QUANT, 384, 8},     {TPU_OP_QUANT, 32, 16},    {TPU_OP_QUANT, 1536, 4},
        {TPU_OP_QUANT, 7, 5},       {TPU_OP_SOFTMAX, 100, 12}, {TPU_OP_SOFTMAX, 128, 4},
        {TPU_OP_SOFTMAX, 1, 3},     {TPU_OP_LAYERNORM, 384, 6}, {TPU_OP_GELU, 384, 4},
        {TPU_OP_GELU, 1536, 2},
    };
    uint32_t failed = 0;
    uart_puts("Operator self-test:\n");
    for (uint32_t t = 0; t < sizeof cases / sizeof cases[0]; t++) {
        failed += op_selftest_one(cases[t][0], cases[t][1], cases[t][2]);
    }
    uart_puts(failed ? "Operator self-test FAILED\n" : "Operator self-test PASSED\n");
    return failed;
}
