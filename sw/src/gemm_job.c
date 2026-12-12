#include "gemm_job.h"
#include "axi_dma.h"
#include "board.h"
#include "cache.h"
#include "tpu.h"

/* ---------------- runner ---------------- */

static enum job_err job_fail(struct job_desc *job, enum job_err err) {
    job->err      = err;
    job->status   = tpu_status();
    job->cycles   = tpu_cycles();
    job->received = 0;
    dma_reset();
    tpu_soft_reset();
    return err;
}

enum job_err job_run(struct job_desc *job) {
    uint64_t t0      = timer_ticks();
    uint64_t timeout = timer_freq(); /* 1 s per step; a full job is a few ms */

    if (job->dim_k == 0 || job->dim_k > TPU_K_MAX || job->dim_mt == 0 || job->dim_mt > TPU_MT_MAX ||
        job->dim_nt == 0 || job->dim_nt > TPU_NT_MAX || job->batch == 0 ||
        job->batch > TPU_BATCH_MAX || job->in_len == 0 || job->in_len > DMA_MAX_LENGTH ||
        job->w_len > DMA_MAX_LENGTH || job->out_len > DMA_MAX_LENGTH ||
        job->out_len < job_out_bytes(job->dim_mt, job->dim_nt, job->batch)) {
        job->err = JOB_ERR_ARGS;
        return JOB_ERR_ARGS;
    }

    /* The DMA does not snoop the caches: write the input back, drop the result lines. */
    uint64_t tc = timer_ticks();
    dcache_clean_range((const void *)(uintptr_t)job->in_addr, job->in_len);
    dcache_flush_range((const void *)(uintptr_t)job->out_addr, job->out_len);
    uint64_t cache_ticks = timer_ticks() - tc;

    tpu_clear_status();
    tpu_start(job->dim_k, job->dim_mt, job->dim_nt, job->batch);
    dma_start(DMA_S2MM, job->out_addr, job->out_len);
    dma_start(DMA_MM2S, job->in_addr, job->in_len);
    if (dma_wait(DMA_MM2S, timeout)) {
        return job_fail(job, JOB_ERR_MM2S);
    }
    if (job->w_len) {
        dma_start(DMA_MM2S, job->w_addr, job->w_len);
        if (dma_wait(DMA_MM2S, timeout)) {
            return job_fail(job, JOB_ERR_MM2S);
        }
    }
    if (dma_wait(DMA_S2MM, timeout)) {
        return job_fail(job, JOB_ERR_S2MM);
    }
    uint64_t end = timer_ticks() + timeout;
    while (!(tpu_status() & TPU_STATUS_DONE)) {
        if (timer_ticks() > end) {
            return job_fail(job, JOB_ERR_DONE);
        }
    }

    job->status   = tpu_status();
    job->cycles   = tpu_cycles();
    job->received = dma_s2mm_received();
    tpu_clear_status();
    tc = timer_ticks();
    dcache_inval_range((const void *)(uintptr_t)job->out_addr, job->out_len);
    cache_ticks += timer_ticks() - tc;
    job->ticks = (uint32_t)(timer_ticks() - t0);
    job->rsvd  = (uint32_t)cache_ticks;

    if (job->status & TPU_STATUS_PROTO_ERR) {
        job->err = JOB_ERR_PROTO;
    }
    else if (job->received != job_out_bytes(job->dim_mt, job->dim_nt, job->batch)) {
        job->err = JOB_ERR_SHORT;
    }
    else {
        job->err = JOB_OK;
    }
    return (enum job_err)job->err;
}

/* ---------------- packing ---------------- */

static uint32_t ceil16(uint32_t v) {
    return (v + 15u) / 16u;
}

static void put32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)v;
    p[1] = (uint8_t)(v >> 8);
    p[2] = (uint8_t)(v >> 16);
    p[3] = (uint8_t)(v >> 24);
}

uint32_t job_pack(const struct job_fields *f, uint8_t *dst) {
    uint8_t *p  = dst;
    uint32_t mt = ceil16(f->m);
    uint32_t nt = ceil16(f->n);

    for (uint32_t rt = 0; rt < mt; rt++) {
        for (uint32_t r = 0; r < 16; r++) { /* 4 beats: {5'b0, s_row[6:0], m_row[19:0]} */
            uint32_t i = 16u * rt + r;
            uint32_t w = 0;
            if (i < f->m) {
                w = ((uint32_t)(f->s_row[i] & 0x7F) << 20) | (f->m_row[i] & 0xFFFFFu);
            }
            put32(p, w);
            p += 4;
        }
        for (uint32_t k = 0; k < f->k; k++) { /* beat k = A[16rt..16rt+15, k] */
            for (uint32_t r = 0; r < 16; r++) {
                uint32_t i = 16u * rt + r;
                *p++       = i < f->m ? (uint8_t)f->a[i * f->k + k] : 0;
            }
        }
    }
    for (uint32_t ct = 0; ct < nt; ct++) {
        for (uint32_t c = 0; c < 16; c++) { /* 2 beats: {4'b0, n_col[4:0], m_col[6:0]} */
            uint32_t j = 16u * ct + c;
            uint32_t h =
                j < f->n ? ((uint32_t)(f->n_col[j] & 0x1F) << 7) | (f->m_col[j] & 0x7F) : 0;
            p[0] = (uint8_t)h;
            p[1] = (uint8_t)(h >> 8);
            p += 2;
        }
        for (uint32_t c = 0; c < 16; c++) { /* 4 beats: bias */
            uint32_t j = 16u * ct + c;
            put32(p, j < f->n && f->bias ? (uint32_t)f->bias[j] : 0);
            p += 4;
        }
        for (uint32_t k = 0; k < f->k; k++) { /* beat k = B[k, 16ct..16ct+15] */
            for (uint32_t c = 0; c < 16; c++) {
                uint32_t j = 16u * ct + c;
                *p++       = j < f->n ? (uint8_t)f->b[k * f->n + j] : 0;
            }
        }
    }
    return (uint32_t)(p - dst);
}

/* ---------------- reference (model/golden/gemm_job.py) ---------------- */

uint32_t job_reference(const struct job_fields *f, int32_t *c) {
    uint32_t overflows = 0;
    for (uint32_t i = 0; i < f->m; i++) {
        for (uint32_t j = 0; j < f->n; j++) {
            int64_t acc = 0;
            for (uint32_t k = 0; k < f->k; k++) {
                acc += (int64_t)f->a[i * f->k + k] * f->b[k * f->n + j];
            }
            int64_t product = acc * ((int64_t)f->m_row[i] * f->m_col[j]);
            int     shift   = f->s_row[i] + f->n_col[j];
            int64_t v;
            if (shift > 0) {
                v = (product + ((int64_t)1 << (shift - 1))) >> shift;
            }
            else {
                v = product << -shift;
            }
            v += f->bias ? f->bias[j] : 0;
            if (v < INT32_MIN || v > INT32_MAX) {
                overflows++;
            }
            c[i * f->n + j] = (int32_t)v;
        }
    }
    return overflows;
}

int32_t job_result(const uint8_t *out, uint32_t mt, uint32_t i, uint32_t j) {
    uint32_t       rt = i / 16u, r = i % 16u, ct = j / 16u, col = j % 16u;
    const uint8_t *p = out + (((ct * mt + rt) * 16u + r) * 64u) + col * 4u;
    return (int32_t)((uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 |
                     (uint32_t)p[3] << 24);
}
