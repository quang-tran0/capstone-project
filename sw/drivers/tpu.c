#include "tpu.h"
#include "board.h"

uint32_t tpu_version(void) {
    return reg_read(TPU_BASE + TPU_VERSION);
}

void tpu_soft_reset(void) {
    reg_write(TPU_BASE + TPU_CTRL, TPU_CTRL_SOFT_RESET);
    tpu_clear_status();
}

void tpu_start(uint32_t k, uint32_t mt, uint32_t nt, uint32_t batch) {
    reg_write(TPU_BASE + TPU_OP, TPU_OP_GEMM);
    reg_write(TPU_BASE + TPU_DIM_K, k);
    reg_write(TPU_BASE + TPU_DIM_MT, mt);
    reg_write(TPU_BASE + TPU_DIM_NT, nt);
    reg_write(TPU_BASE + TPU_BATCH, batch);
    reg_write(TPU_BASE + TPU_CTRL, TPU_CTRL_START);
}

void tpu_start_op(enum tpu_op op, uint32_t len, uint32_t rows) {
    reg_write(TPU_BASE + TPU_OP, (uint32_t)op);
    reg_write(TPU_BASE + TPU_OP_LEN, len);
    reg_write(TPU_BASE + TPU_OP_ROWS, rows);
    reg_write(TPU_BASE + TPU_CTRL, TPU_CTRL_START);
}

uint32_t tpu_status(void) {
    return reg_read(TPU_BASE + TPU_STATUS);
}

void tpu_clear_status(void) {
    reg_write(TPU_BASE + TPU_STATUS, TPU_STATUS_DONE | TPU_STATUS_OVERFLOW | TPU_STATUS_PROTO_ERR);
}

uint32_t tpu_cycles(void) {
    return reg_read(TPU_BASE + TPU_CYCLES);
}
