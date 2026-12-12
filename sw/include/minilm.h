/* MiniLM sentence embedding on the KV260: the integer operators run on the PS (ops.c), every
 * matrix product is a GEMM job on the PL. The model parameters are written into DDR by the
 * host (sw/host/model_image.py) and described by struct model_desc.
 */
#ifndef MINILM_H
#define MINILM_H

#include <stdint.h>

#include "gemm_job.h"

#define ML_HIDDEN     384
#define ML_HEADS      12
#define ML_HEAD_DIM   32
#define ML_INTER      1536
#define ML_LAYERS     12
#define ML_MAX_TOKENS 128
#define ML_NUM_LN     (1 + 2 * ML_LAYERS)

/* ---- model parameters in DDR, written by the host ---- */

#define MODEL_DESC_ADDR 0x1F000000u
#define MODEL_MAGIC     0x314C444Du /* "MDL1" */

struct layer_desc {
    uint32_t qkv, qkv_len;   /* COL packets of [Wq | Wk | Wv], N = 1152 */
    uint32_t o, o_len;       /* attention output dense */
    uint32_t ffn1, ffn1_len; /* intermediate dense, N = 1536 */
    uint32_t ffn2, ffn2_len; /* output dense, K = 1536 */
};

struct model_desc {
    uint32_t          magic, size; /* MODEL_MAGIC, sizeof(struct model_desc) */
    uint32_t          vocab, max_pos, type_vocab, rsvd;
    uint32_t          word_codes, word_m, word_n; /* int8[vocab][384], uint8[vocab], uint8[vocab] */
    uint32_t          pos_codes, pos_m, pos_n;
    uint32_t          type_codes, type_m, type_n;
    uint32_t          lut_rsqrt, lut_recip, lut_exp2, lut_phi, lut_recip_m; /* uint32 arrays */
    uint32_t          ln_gamma[ML_NUM_LN], ln_beta[ML_NUM_LN]; /* int32[384]: 0 = embeddings, then
                                                         attention / output LN per layer */
    struct layer_desc layer[ML_LAYERS];
};

/* Header of the image written by the host (sw/host/model_image.py): the runner checks the
 * checksum of every segment on CMD_SYNC, because DDR may not keep its content when the board
 * is reset and loaded again. */
#define IMAGE_HEADER_ADDR  0x1F001000u
#define IMAGE_MAGIC        0x31474D49u /* "IMG1" */
#define IMAGE_MAX_SEGMENTS 160

struct image_header {
    uint32_t magic, size;
    uint8_t  sha1[20];
    uint32_t n_segments, rsvd[2];
    uint64_t checksum; /* sum of word_i * (2 i + 1), 64-bit words, i across segments */
    uint32_t segment[IMAGE_MAX_SEGMENTS][2]; /* address, length */
};

/* ---- command and result, in the uncached mailbox region ---- */

#define CMD_ADDR    0x10900000u
#define RESULT_ADDR 0x10910000u
#define DB_ADDR     0x2F000000u /* int32[DB_MAX][384] stored embeddings (cached) */
#define DB_MAX      1000u

struct embed_cmd {
    uint32_t n_tokens;   /* 1..128 */
    uint32_t db_store;   /* slot + 1 to store the embedding, 0 = do not store */
    uint32_t db_compare; /* cosine against db entries 0..db_compare-1 */
    uint32_t cpu_gemm;   /* 1: GEMM jobs on the CPU instead of the PL */
    uint32_t tokens[ML_MAX_TOKENS];
};

enum ml_time {
    T_TOTAL,   /* whole command */
    T_EMBED,   /* embedding lookup and sum */
    T_LN,      /* LayerNorm */
    T_QUANT,   /* runtime quantization */
    T_SOFTMAX, /* softmax and 1/(127 E) */
    T_GELU,
    T_RESID,  /* residual additions */
    T_PACK,   /* building the input streams */
    T_PL,     /* GEMM jobs: tpu_top + DMA, start to done */
    T_CACHE,  /* cache maintenance around the DMA */
    T_UNPACK, /* reading the result streams */
    T_POOL,   /* mean pooling */
    T_COSINE, /* cosine against the db */
    T_COUNT
};

enum ml_job { J_QKV, J_SCORE, J_CONTEXT, J_ATTN_OUT, J_FFN1, J_FFN2, J_KINDS };

struct embed_result {
    uint32_t status; /* 0 = ok, else enum job_err of the failing job (+100 for bad command) */
    uint32_t n_tokens;
    uint32_t jobs;
    uint32_t timer_hz;
    uint64_t ticks[16];              /* enum ml_time */
    uint64_t layer_ticks[ML_LAYERS]; /* whole encoder layer */
    uint64_t job_cycles[J_KINDS];    /* tpu CYCLES per job kind (sum over layers) */
    uint64_t job_ticks[J_KINDS];     /* T_PL per job kind */
    uint64_t job_bytes[J_KINDS];     /* MM2S bytes (input stream + weights) per job kind */
    int32_t  embedding[ML_HIDDEN];
    int32_t  scores[DB_MAX]; /* Q.15 cosine */
};

/* ---- platform hooks: board (sw/src/main.c) or host test (sw/host/minilm_host.c) ---- */

uint64_t plat_ticks(void);
void    *plat_ptr(uint32_t addr);    /* DDR address -> pointer */
uint32_t plat_addr(const void *ptr); /* pointer -> DDR address */
/* GEMM jobs on the PL (0, default) or on the CPU (1, sw/src/gemm_cpu.c), for comparison. */
void plat_set_cpu_gemm(int on);
int  plat_cpu_gemm(void);
/* Runs one job; the input stream and the result buffer are in the work area. */
enum job_err plat_gemm(struct job_desc *job);

/* Work area of the model in DDR (cached on the board). */
#define WORK_ADDR 0x30000000u
#define WORK_SIZE 0x01000000u

/* Checks the model description; returns 0 when usable. */
int ml_init(const struct model_desc *desc);
/* Embeds one sentence; fills res (embedding, timing). Returns res->status. */
uint32_t ml_embed(const struct embed_cmd *cmd, struct embed_result *res);

#endif
