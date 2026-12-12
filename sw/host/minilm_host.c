/* Host build of sw/src/minilm.c for testing against the NumPy model (sw/host/test_minilm.py).
 *
 * The board's DDR window [0x1000_0000, 0x3100_0000) is one host buffer; the model image is
 * loaded at its address. plat_gemm decodes the job's input stream exactly as the PL reads it
 * (spec, section "Stream Format") and computes the job (spec Eq. 3.1), so the stream packing
 * of minilm.c is tested too.
 *
 *   minilm_host <image.bin> <image base>      then one sentence per stdin line (token ids);
 *   prints one line per sentence: the 384 embedding values, then the cosine against every
 *   sentence so far (Q.15).
 */
#define _POSIX_C_SOURCE 200809L /* NOLINT(bugprone-reserved-identifier) */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "gemm_cpu.h"
#include "minilm.h"

#define DDR_BASE 0x10000000u
#define DDR_SIZE 0x21000000u

static uint8_t *ddr;

void *plat_ptr(uint32_t addr) {
    if (addr < DDR_BASE || addr - DDR_BASE >= DDR_SIZE) {
        fprintf(stderr, "address 0x%08x outside the host DDR window\n", addr);
        exit(2);
    }
    return ddr + (addr - DDR_BASE);
}

uint32_t plat_addr(const void *ptr) {
    return (uint32_t)((const uint8_t *)ptr - ddr) + DDR_BASE;
}

uint64_t plat_ticks(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ull + (uint64_t)ts.tv_nsec;
}

/* The MM2S byte stream: the input transfer, then the weight transfer. */
struct reader {
    const uint8_t *seg[2];
    uint32_t       len[2], pos, total;
};

static uint8_t rd8(struct reader *r) {
    uint32_t p = r->pos++;
    if (p >= r->total) {
        fprintf(stderr, "stream too short\n");
        exit(3);
    }
    return p < r->len[0] ? r->seg[0][p] : r->seg[1][p - r->len[0]];
}

static uint32_t rd(struct reader *r, int bytes) {
    uint32_t v = 0;
    for (int i = 0; i < bytes; i++) {
        v |= (uint32_t)rd8(r) << (8 * i);
    }
    return v;
}

static int64_t rshift(int64_t v, int s) {
    return s > 0 ? (v + ((int64_t)1 << (s - 1))) >> s : v * ((int64_t)1 << -s);
}

static int cpu_gemm;

void plat_set_cpu_gemm(int on) {
    cpu_gemm = on;
}

int plat_cpu_gemm(void) {
    return cpu_gemm;
}

static enum job_err decode_gemm(struct job_desc *job);

enum job_err plat_gemm(struct job_desc *job) {
    return cpu_gemm ? gemm_cpu(job) : decode_gemm(job);
}

static enum job_err decode_gemm(struct job_desc *job) {
    struct reader r = {{plat_ptr(job->in_addr), job->w_len ? plat_ptr(job->w_addr) : NULL},
                       {job->in_len, job->w_len},
                       0,
                       job->in_len + job->w_len};
    uint32_t      k = job->dim_k, mt = job->dim_mt, nt = job->dim_nt, M = 16 * mt, N = 16 * nt;
    int8_t       *a = malloc((size_t)M * k), *b = malloc((size_t)k * N);
    uint32_t      m_row[128], m_col[1536], n_col[1536];
    int32_t       s_row[128], bias[1536];
    int32_t      *out = plat_ptr(job->out_addr);
    job->cycles       = 0;
    for (uint32_t s = 0; s < job->batch; s++) {
        for (uint32_t rt = 0; rt < mt; rt++) {
            for (int i = 0; i < 16; i++) {
                uint32_t w         = rd(&r, 4);
                m_row[16 * rt + i] = w & 0xFFFFF;
                int32_t sr         = (int32_t)((w >> 20) & 0x7F);
                s_row[16 * rt + i] = sr >= 64 ? sr - 128 : sr;
            }
            for (uint32_t kk = 0; kk < k; kk++) {
                for (int i = 0; i < 16; i++) {
                    a[(16 * rt + i) * k + kk] = (int8_t)rd8(&r);
                }
            }
        }
        for (uint32_t ct = 0; ct < nt; ct++) {
            for (int c = 0; c < 16; c++) {
                uint32_t h         = rd(&r, 2);
                m_col[16 * ct + c] = h & 0x7F;
                n_col[16 * ct + c] = (h >> 7) & 0x1F;
            }
            for (int c = 0; c < 16; c++) {
                bias[16 * ct + c] = (int32_t)rd(&r, 4);
            }
            for (uint32_t kk = 0; kk < k; kk++) {
                for (int c = 0; c < 16; c++) {
                    b[kk * N + 16 * ct + c] = (int8_t)rd8(&r);
                }
            }
        }
        for (uint32_t ct = 0; ct < nt; ct++) {
            for (uint32_t rt = 0; rt < mt; rt++) {
                for (int i = 0; i < 16; i++) {
                    for (int c = 0; c < 16; c++) {
                        uint32_t row = 16 * rt + i, col = 16 * ct + c;
                        int64_t  acc = 0;
                        for (uint32_t kk = 0; kk < k; kk++) {
                            acc += (int64_t)a[row * k + kk] * b[kk * N + col];
                        }
                        int64_t v = rshift(acc * ((int64_t)m_row[row] * m_col[col]),
                                           s_row[row] + (int)n_col[col]) +
                                    bias[col];
                        *out++    = (int32_t)v;
                    }
                }
            }
        }
    }
    free(a);
    free(b);
    job->ticks = job->rsvd = 0;
    job->err               = r.pos == r.total ? JOB_OK : JOB_ERR_PROTO;
    if (job->err) {
        fprintf(stderr, "stream length %u, job read %u bytes\n", r.total, r.pos);
    }
    return (enum job_err)job->err;
}

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "usage: %s image.bin image_base\n", argv[0]);
        return 1;
    }
    ddr = calloc(1, DDR_SIZE);
    plat_set_cpu_gemm(getenv("GEMM_CPU") != NULL);
    FILE    *f    = fopen(argv[1], "rb");
    uint32_t base = (uint32_t)strtoul(argv[2], NULL, 0);
    if (!ddr || !f) {
        perror("setup");
        if (f) {
            fclose(f);
        }
        return 1;
    }
    size_t n = fread(plat_ptr(base), 1, DDR_SIZE - (base - DDR_BASE), f);
    fclose(f);
    if (n == 0 || ml_init(plat_ptr(MODEL_DESC_ADDR))) {
        fprintf(stderr, "bad model image\n");
        return 1;
    }
    struct embed_cmd    *cmd = plat_ptr(CMD_ADDR);
    struct embed_result *res = plat_ptr(RESULT_ADDR);
    char                 line[1 << 16];
    uint32_t             count = 0;
    while (fgets(line, sizeof line, stdin)) {
        memset(cmd, 0, sizeof *cmd);
        char *p = line, *e;
        for (;;) {
            unsigned long v = strtoul(p, &e, 10);
            if (e == p) {
                break;
            }
            cmd->tokens[cmd->n_tokens++] = (uint32_t)v;
            p                            = e;
        }
        cmd->db_store   = ++count;
        cmd->db_compare = count;
        if (ml_embed(cmd, res)) {
            fprintf(stderr, "embed failed: status %u\n", res->status);
            return 1;
        }
        for (int d = 0; d < ML_HIDDEN; d++) {
            printf("%d ", res->embedding[d]);
        }
        printf("|");
        for (uint32_t i = 0; i < count; i++) {
            printf(" %d", res->scores[i]);
        }
        printf("\n");
        fflush(stdout);
    }
    return 0;
}
