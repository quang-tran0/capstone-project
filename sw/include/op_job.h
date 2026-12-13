/* One operator job of the PL operator engine (docs/hw/op_engine.md): stream sizes, packing,
 * the runner that drives tpu_top and axi_dma, and a self-test against the C operators of
 * ops.c (bit exact). Needs a bitstream with VERSION >= TPU_VERSION_OPS.
 *
 * Streams: four int32 lanes per 16-byte beat, a row of len values takes ceil(len/4) beats,
 * lanes past the end are padding. QUANT and SOFTMAX return ceil(len/16) beats of INT8 codes
 * per row, then a trailer beat (QUANT: m, n; SOFTMAX: E, m, n of 1/(127 E)). LAYERNORM
 * takes G = gamma * sqrt(len) (Q.10) and B = beta (Q.16) before the rows.
 */
#ifndef OP_JOB_H
#define OP_JOB_H

#include <stdint.h>

#include "gemm_job.h"
#include "tpu.h"

#define OP_LEN_MAX    1536u
#define OP_LN_LEN_MAX 384u
#define OP_ROWS_MAX   65535u

struct op_desc {
    uint32_t op, len, rows;     /* register values (enum tpu_op) */
    uint32_t in_addr, in_len;   /* input stream: (G, B,) rows */
    uint32_t out_addr, out_len; /* result buffer */
    uint32_t status;            /* tpu STATUS at the end of the job */
    uint32_t cycles;            /* tpu CYCLES */
    uint32_t err;               /* enum job_err */
    uint32_t received;          /* bytes written by S2MM */
    uint32_t ticks;             /* generic timer ticks of the whole job */
};

static inline uint32_t op_row_beats(uint32_t len) {
    return (len + 3u) / 4u;
}

/* Beats of one output row. */
static inline uint32_t op_out_row_beats(uint32_t op, uint32_t len) {
    return (op == TPU_OP_QUANT || op == TPU_OP_SOFTMAX) ? (len + 15u) / 16u + 1u
                                                         : op_row_beats(len);
}

static inline uint32_t op_in_bytes(uint32_t op, uint32_t len, uint32_t rows) {
    uint32_t params = op == TPU_OP_LAYERNORM ? 2u * op_row_beats(len) : 0u;
    return 16u * (params + rows * op_row_beats(len));
}

static inline uint32_t op_out_bytes(uint32_t op, uint32_t len, uint32_t rows) {
    return 16u * rows * op_out_row_beats(op, len);
}

/* Runs one operator job and fills status, cycles, err, received, ticks. Returns err. */
enum job_err op_run(struct op_desc *job);

/* Writes `rows` rows of `len` int32 (row r at x + r * ld) as beats; padding lanes 0.
 * Returns the end of the stream. LAYERNORM: write G and B first, each as one row. */
uint8_t *op_pack_rows(uint8_t *dst, const int32_t *x, uint32_t len, uint32_t rows, uint32_t ld);

/* Output of row r: its first beat. Codes are bytes 0..len-1 from there; the trailer words of
 * QUANT / SOFTMAX follow at op_trailer(). */
static inline const uint8_t *op_out_row(const uint8_t *out, uint32_t op, uint32_t len,
                                        uint32_t r) {
    return out + 16u * r * op_out_row_beats(op, len);
}

static inline const int32_t *op_trailer(const uint8_t *out, uint32_t op, uint32_t len,
                                        uint32_t r) {
    return (const int32_t *)(op_out_row(out, op, len, r) + 16u * ((len + 15u) / 16u));
}

/* Random jobs of every operator, checked against ops.c; prints to the UART.
 * Returns the number of failed jobs. */
uint32_t op_selftest(void);

#endif
