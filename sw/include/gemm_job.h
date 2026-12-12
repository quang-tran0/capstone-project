/* One GEMM job: stream packing (spec, section "Stream Format"), a C reference of the job
 * (spec Eq. 3.1, model/golden/gemm_job.py) and the runner that drives tpu_top and axi_dma.
 */
#ifndef GEMM_JOB_H
#define GEMM_JOB_H

#include <stdint.h>

/* Job descriptor in DDR, 64 bytes. Written by the host (or the self-test); the runner fills
 * status, cycles and err. Addresses are physical DDR addresses below 4 GiB. */
struct job_desc {
    uint32_t dim_k, dim_mt, dim_nt, batch; /* register values */
    uint32_t in_addr, in_len;              /* ROW packets (and COL packets of batched jobs) */
    uint32_t w_addr, w_len;                /* COL packets of a weight job; w_len = 0: none */
    uint32_t out_addr, out_len;            /* result buffer */
    uint32_t status;                       /* tpu STATUS at the end of the job */
    uint32_t cycles;                       /* tpu CYCLES */
    uint32_t err;                          /* enum job_err */
    uint32_t received;                     /* bytes written by S2MM */
    uint32_t ticks;                        /* generic timer ticks of the whole job */
    uint32_t rsvd;                         /* generic timer ticks of cache maintenance */
};

enum job_err {
    JOB_OK = 0,
    JOB_ERR_ARGS,  /* dimensions or lengths out of range */
    JOB_ERR_MM2S,  /* MM2S timeout or DMA error */
    JOB_ERR_S2MM,  /* S2MM timeout or DMA error */
    JOB_ERR_DONE,  /* STATUS.DONE never set */
    JOB_ERR_PROTO, /* STATUS.PROTO_ERR */
    JOB_ERR_SHORT, /* S2MM received fewer bytes than the job produces */
};

/* Bytes of the result stream: 16 rows x 64 bytes per output tile. */
static inline uint32_t job_out_bytes(uint32_t mt, uint32_t nt, uint32_t batch) {
    return batch * mt * nt * 16u * 64u;
}

/* Runs one job on the PL and fills status, cycles, err, received, ticks. Returns err. */
enum job_err job_run(struct job_desc *job);

/* ---- self-test helpers: one job with MT x NT tiles, BATCH = 1 ---- */

struct job_fields {
    uint32_t        m, k, n; /* M <= 16 MT, N <= 16 NT; padded with zero codes */
    const int8_t   *a;       /* M x K, row major */
    const int8_t   *b;       /* K x N, row major */
    const uint32_t *m_row;   /* M, 20 bits */
    const int8_t   *s_row;   /* M, 7 bits signed */
    const uint8_t  *m_col;   /* N, 7 bits */
    const uint8_t  *n_col;   /* N, 5 bits */
    const int32_t  *bias;    /* N, Q.16 */
};

/* Packs ROW then COL packets (one transfer). Returns the number of bytes written. */
uint32_t job_pack(const struct job_fields *f, uint8_t *dst);

/* Reference result C[i][j] (M x N, row major) and overflow flags; returns the overflow count. */
uint32_t job_reference(const struct job_fields *f, int32_t *c);

/* Result C[i][j] read from the output stream of a job with BATCH = 1. */
int32_t job_result(const uint8_t *out, uint32_t mt, uint32_t i, uint32_t j);

#endif
