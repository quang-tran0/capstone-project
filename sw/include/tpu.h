/* tpu_top register driver (spec, chapter "Register Description"). */
#ifndef TPU_H
#define TPU_H

#include <stdint.h>

#define TPU_CTRL    0x00u
#define TPU_STATUS  0x04u
#define TPU_DIM_K   0x08u
#define TPU_DIM_MT  0x0Cu
#define TPU_DIM_NT  0x10u
#define TPU_BATCH   0x14u
#define TPU_CYCLES  0x18u
#define TPU_VERSION 0x1Cu
#define TPU_OP      0x20u /* VERSION >= 0x0002_0000: operator engine (docs/hw/op_engine.md) */
#define TPU_OP_LEN  0x24u
#define TPU_OP_ROWS 0x28u

enum tpu_op {
    TPU_OP_GEMM      = 0,
    TPU_OP_QUANT     = 1,
    TPU_OP_LAYERNORM = 2,
    TPU_OP_SOFTMAX   = 3,
    TPU_OP_GELU      = 4,
};
#define TPU_VERSION_OPS 0x00020000u /* first VERSION with the operator engine */

#define TPU_CTRL_START      (1u << 0)
#define TPU_CTRL_SOFT_RESET (1u << 1)
#define TPU_CTRL_IRQ_EN     (1u << 2)

#define TPU_STATUS_BUSY      (1u << 0)
#define TPU_STATUS_DONE      (1u << 1)
#define TPU_STATUS_OVERFLOW  (1u << 2)
#define TPU_STATUS_PROTO_ERR (1u << 3)

#define TPU_K_MAX     1536u
#define TPU_MT_MAX    8u
#define TPU_NT_MAX    96u
#define TPU_BATCH_MAX 12u

uint32_t tpu_version(void);
void     tpu_soft_reset(void);
/* Writes OP = GEMM (ignored by a bitstream without the engine), the dimension registers and
 * CTRL.START. */
void     tpu_start(uint32_t k, uint32_t mt, uint32_t nt, uint32_t batch);
/* Writes OP, OP_LEN, OP_ROWS and CTRL.START: an operator job. */
void     tpu_start_op(enum tpu_op op, uint32_t len, uint32_t rows);
uint32_t tpu_status(void);
/* Clears DONE, OVERFLOW and PROTO_ERR. */
void     tpu_clear_status(void);
uint32_t tpu_cycles(void);

#endif
