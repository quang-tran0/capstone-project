/* A GEMM job computed by the CPU instead of the PL, for the "everything on the ARM" baseline.
 * Reads the same input stream and weight packets as the PL (spec, section "Stream Format")
 * and writes the same result stream, so minilm.c runs unchanged and stays bit exact.
 * Built with -O3 and the FP/SIMD unit: GCC vectorizes the 16-lane multiply-accumulate with
 * NEON (one A53 core).
 */
#include "gemm_cpu.h"
#include "minilm.h"

static int64_t rshift(int64_t v, int s) {
    return s > 0 ? (v + ((int64_t)1 << (s - 1))) >> s : v * ((int64_t)1 << -s);
}

static uint32_t rd32(const uint8_t *p) {
    return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}

/* One 16 x 16 output tile: A beats a[k][0..15] (rows), B beats b[k][0..15] (columns). */
static void tile(const int8_t *restrict a, const int8_t *restrict b, uint32_t k,
                 const uint32_t *m_row, const int32_t *s_row, const uint8_t *col_hdr,
                 const uint8_t *bias, int32_t *restrict out) {
    for (int i = 0; i < 16; i++) {
        int32_t acc[16] = {0};
        for (uint32_t kk = 0; kk < k; kk++) {
            int16_t       x  = (int16_t)a[16 * kk + i];
            const int8_t *bk = b + 16 * kk;
            for (int j = 0; j < 16; j++) {
                acc[j] += x * bk[j];
            }
        }
        for (int j = 0; j < 16; j++) {
            uint32_t h      = (uint32_t)col_hdr[2 * j] | (uint32_t)col_hdr[2 * j + 1] << 8;
            int64_t  m      = (int64_t)m_row[i] * (h & 0x7F);
            int      s      = s_row[i] + (int)((h >> 7) & 0x1F);
            out[i * 16 + j] = (int32_t)(rshift(acc[j] * m, s) + (int32_t)rd32(bias + 4 * j));
        }
    }
}

enum job_err gemm_cpu(struct job_desc *job) {
    uint64_t       t0 = plat_ticks();
    uint32_t       k = job->dim_k, mt = job->dim_mt, nt = job->dim_nt;
    const uint8_t *p   = plat_ptr(job->in_addr);
    const uint8_t *end = p + job->in_len;
    int32_t       *out = plat_ptr(job->out_addr);
    uint32_t       m_row[8 * 16];
    int32_t        s_row[8 * 16];
    const int8_t  *a_beats[8];
    for (uint32_t s = 0; s < job->batch; s++) {
        for (uint32_t rt = 0; rt < mt; rt++) {
            for (int i = 0; i < 16; i++) {
                uint32_t w         = rd32(p + 4 * i);
                int32_t  sr        = (int32_t)((w >> 20) & 0x7F);
                m_row[16 * rt + i] = w & 0xFFFFF;
                s_row[16 * rt + i] = sr >= 64 ? sr - 128 : sr;
            }
            a_beats[rt] = (const int8_t *)(p + 64);
            p += 64 + 16 * k;
        }
        const uint8_t *c = job->w_len ? plat_ptr(job->w_addr) : p;
        for (uint32_t ct = 0; ct < nt; ct++) {
            const uint8_t *hdr = c, *bias = c + 32;
            const int8_t  *b = (const int8_t *)(c + 96);
            for (uint32_t rt = 0; rt < mt; rt++) {
                tile(a_beats[rt], b, k, m_row + 16 * rt, s_row + 16 * rt, hdr, bias, out);
                out += 256;
            }
            c += 96 + 16 * k;
        }
        if (!job->w_len) {
            p = c;
        }
    }
    job->cycles   = 0;
    job->status   = 0;
    job->received = job_out_bytes(mt, nt, job->batch);
    job->rsvd     = 0;
    job->ticks    = (uint32_t)(plat_ticks() - t0);
    job->err      = p == end ? JOB_OK : JOB_ERR_PROTO;
    return (enum job_err)job->err;
}
