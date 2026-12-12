/* MiniLM encoder: integer operators on the PS (ops.c), GEMM jobs on the PL.
 * Same order of operations as model/golden (model.py, layers/), so the embedding is bit exact.
 * One sentence at a time, all tokens valid (no padding).
 */
#include "minilm.h"
#include "ops.h"

static const struct model_desc *md;
static struct luts              lut;
static struct embed_result     *res;

/* work buffers */
static int32_t      *h, *h1, *qkv, *ctx, *ffn, *scores;
static int8_t       *xc, *qkvc, *pc;
static struct scale *xs, *qs, *ks, *vs, *inv;
static uint8_t      *in_buf, *out_buf;

#define IN_BUF_SIZE  0x00100000u
#define OUT_BUF_SIZE 0x00100000u

static uint8_t *carve(uint32_t *off, uint32_t size) {
    uint8_t *p = plat_ptr(WORK_ADDR + *off);
    *off += (size + 63u) & ~63u;
    return p;
}

int ml_init(const struct model_desc *desc) {
    if (desc->magic != MODEL_MAGIC || desc->size != sizeof(struct model_desc)) {
        return -1;
    }
    md          = desc;
    lut.rsqrt   = plat_ptr(desc->lut_rsqrt);
    lut.recip   = plat_ptr(desc->lut_recip);
    lut.exp2    = plat_ptr(desc->lut_exp2);
    lut.phi     = plat_ptr(desc->lut_phi);
    lut.recip_m = plat_ptr(desc->lut_recip_m);

    const uint32_t T = ML_MAX_TOKENS, H = ML_HIDDEN;
    uint32_t       off = 0;
    h                  = (int32_t *)carve(&off, T * H * 4);
    h1                 = (int32_t *)carve(&off, T * H * 4);
    qkv                = (int32_t *)carve(&off, T * 3 * H * 4);
    ctx                = (int32_t *)carve(&off, T * H * 4);
    ffn                = (int32_t *)carve(&off, T * ML_INTER * 4);
    scores             = (int32_t *)carve(&off, ML_HEADS * T * T * 4);
    xc                 = (int8_t *)carve(&off, T * ML_INTER);
    qkvc               = (int8_t *)carve(&off, T * 3 * H);
    pc                 = (int8_t *)carve(&off, ML_HEADS * T * T);
    xs                 = (struct scale *)carve(&off, T * sizeof(struct scale));
    qs                 = (struct scale *)carve(&off, T * ML_HEADS * sizeof(struct scale));
    ks                 = (struct scale *)carve(&off, T * ML_HEADS * sizeof(struct scale));
    vs                 = (struct scale *)carve(&off, H * sizeof(struct scale));
    inv                = (struct scale *)carve(&off, ML_HEADS * T * sizeof(struct scale));
    in_buf             = carve(&off, IN_BUF_SIZE);
    out_buf            = carve(&off, OUT_BUF_SIZE);
    return off <= WORK_SIZE ? 0 : -2;
}

/* ---------------- streams (spec, section "Stream Format") ---------------- */

static uint32_t tiles(uint32_t v) {
    return (v + 15u) / 16u;
}

static uint8_t *put32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)v;
    p[1] = (uint8_t)(v >> 8);
    p[2] = (uint8_t)(v >> 16);
    p[3] = (uint8_t)(v >> 24);
    return p + 4;
}

/* ROW packets of A (m x k), A[i][kk] = a[i * si + kk * sk]. */
static uint8_t *pack_rows(uint8_t *p, const int8_t *a, int si, int sk, int m, int k,
                          const uint32_t *m_row, const int32_t *s_row) {
    for (int rt = 0; rt < (int)tiles(m); rt++) {
        for (int r = 0; r < 16; r++) {
            int i = 16 * rt + r;
            p = put32(p, i < m ? ((uint32_t)(s_row[i] & 0x7F) << 20) | (m_row[i] & 0xFFFFFu) : 0);
        }
        int rows = m - 16 * rt < 16 ? m - 16 * rt : 16;
        for (int kk = 0; kk < k; kk++) {
            const int8_t *col = a + (16 * rt) * si + kk * sk;
            int           r   = 0;
            for (; r < rows; r++) {
                *p++ = (uint8_t)col[r * si];
            }
            for (; r < 16; r++) {
                *p++ = 0;
            }
        }
    }
    return p;
}

/* COL packets of B (k x n), B[kk][j] = b[kk * sk + j * sj], bias 0. */
static uint8_t *pack_cols(uint8_t *p, const int8_t *b, int sk, int sj, int k, int n,
                          const struct scale *col_scale, int scale_stride) {
    for (int ct = 0; ct < (int)tiles(n); ct++) {
        for (int c = 0; c < 16; c++) {
            int      j = 16 * ct + c;
            uint32_t v = 0;
            if (j < n) {
                const struct scale *s = &col_scale[j * scale_stride];
                v                     = ((uint32_t)(s->n & 0x1F) << 7) | (s->m & 0x7F);
            }
            p[0] = (uint8_t)v;
            p[1] = (uint8_t)(v >> 8);
            p += 2;
        }
        for (int c = 0; c < 16; c++) {
            p = put32(p, 0);
        }
        int cols = n - 16 * ct < 16 ? n - 16 * ct : 16;
        for (int kk = 0; kk < k; kk++) {
            const int8_t *row = b + kk * sk + (16 * ct) * sj;
            int           c   = 0;
            for (; c < cols; c++) {
                *p++ = (uint8_t)row[c * sj];
            }
            for (; c < 16; c++) {
                *p++ = 0;
            }
        }
    }
    return p;
}

/* Result of sub-job s: C[i][j] -> dst[i * ld + j] for i < m, j < n. */
static void unpack(int s, int mt, int nt, int m, int n, int32_t *dst, int ld) {
    const int32_t *o = (const int32_t *)out_buf + (uint32_t)s * nt * mt * 256u;
    for (int ct = 0; ct < nt; ct++) {
        for (int rt = 0; rt < mt; rt++, o += 256) {
            for (int r = 0; r < 16; r++) {
                int i = 16 * rt + r;
                if (i >= m) {
                    break;
                }
                for (int c = 0; c < 16; c++) {
                    int j = 16 * ct + c;
                    if (j < n) {
                        dst[i * ld + j] = o[r * 16 + c];
                    }
                }
            }
        }
    }
}

static int run_job(enum ml_job kind, uint32_t k, uint32_t mt, uint32_t nt, uint32_t batch,
                   uint8_t *end, uint32_t w_addr, uint32_t w_len) {
    struct job_desc job = {0};
    job.dim_k           = k;
    job.dim_mt          = mt;
    job.dim_nt          = nt;
    job.batch           = batch;
    job.in_addr         = plat_addr(in_buf);
    job.in_len          = (uint32_t)(end - in_buf);
    job.w_addr          = w_addr;
    job.w_len           = w_len;
    job.out_addr        = plat_addr(out_buf);
    job.out_len         = job_out_bytes(mt, nt, batch);
    enum job_err err    = plat_gemm(&job);
    /* job.ticks: whole job incl. cache maintenance; job.rsvd: cache maintenance only */
    res->ticks[T_PL] += job.ticks - job.rsvd;
    res->ticks[T_CACHE] += job.rsvd;
    res->job_ticks[kind] += job.ticks - job.rsvd;
    res->job_cycles[kind] += job.cycles;
    res->job_bytes[kind] += job.in_len + job.w_len;
    res->jobs++;
    return err;
}

#define TIC(v) uint64_t v = plat_ticks()
/* NOLINTNEXTLINE(bugprone-macro-parentheses): TOC expands to a statement */
#define TOC(cat, v) res->ticks[cat] += plat_ticks() - (v)

/* x (m x k codes with per-row scales) times the weight blob at w -> out (m x n, ld). */
static int linear(enum ml_job kind, int m, int k, uint32_t w, uint32_t w_len, int n, int32_t *out,
                  int ld) {
    uint32_t m_row[ML_MAX_TOKENS];
    int32_t  s_row[ML_MAX_TOKENS];
    TIC(t0);
    for (int i = 0; i < m; i++) {
        m_row[i] = xs[i].m;
        s_row[i] = xs[i].n - 16;
    }
    uint8_t *end = pack_rows(in_buf, xc, k, 1, m, k, m_row, s_row);
    TOC(T_PACK, t0);
    int err = run_job(kind, (uint32_t)k, tiles(m), tiles(n), 1, end, w, w_len);
    if (err) {
        return err;
    }
    TIC(t1);
    unpack(0, (int)tiles(m), (int)tiles(n), m, n, out, ld);
    TOC(T_UNPACK, t1);
    return 0;
}

static void quantize_rows(const int32_t *x, int m, int width) {
    TIC(t0);
    for (int i = 0; i < m; i++) {
        xs[i] = op_quantize(x + i * width, width, 1, xc + i * width, &lut);
    }
    TOC(T_QUANT, t0);
}

static void layernorm_rows(int32_t *x, int m, int index) {
    TIC(t0);
    const int32_t *gamma = plat_ptr(md->ln_gamma[index]);
    const int32_t *beta  = plat_ptr(md->ln_beta[index]);
    for (int i = 0; i < m; i++) {
        op_layernorm(x + i * ML_HIDDEN, gamma, beta, x + i * ML_HIDDEN, &lut);
    }
    TOC(T_LN, t0);
}

static void add_rows(int32_t *dst, const int32_t *src, int count) {
    TIC(t0);
    for (int i = 0; i < count; i++) {
        dst[i] += src[i];
    }
    TOC(T_RESID, t0);
}

static int attention(int n, const struct layer_desc *ld) {
    const int H = ML_HIDDEN, W = 3 * ML_HIDDEN, D = ML_HEAD_DIM;
    int       err;

    /* Q, K, V: one job, N = 1152 */
    quantize_rows(h, n, H);
    err = linear(J_QKV, n, H, ld->qkv, ld->qkv_len, W, qkv, W);
    if (err) {
        return err;
    }

    /* Q, K per token and head; V per channel over the tokens */
    TIC(t0);
    for (int i = 0; i < n; i++) {
        for (int hd = 0; hd < ML_HEADS; hd++) {
            int o                 = i * W + hd * D;
            qs[i * ML_HEADS + hd] = op_quantize(qkv + o, D, 1, qkvc + o, &lut);
            ks[i * ML_HEADS + hd] = op_quantize(qkv + o + H, D, 1, qkvc + o + H, &lut);
        }
    }
    for (int c = 0; c < H; c++) {
        vs[c] = op_quantize(qkv + 2 * H + c, n, W, qkvc + 2 * H + c, &lut);
    }
    TOC(T_QUANT, t0);

    /* scores: 12 heads in one job; 1/sqrt(32) = 5793 * 2^-15 folded into the row fields */
    uint32_t m_row[ML_MAX_TOKENS];
    int32_t  s_row[ML_MAX_TOKENS];
    TIC(t1);
    uint8_t *p = in_buf;
    for (int hd = 0; hd < ML_HEADS; hd++) {
        for (int i = 0; i < n; i++) {
            m_row[i] = qs[i * ML_HEADS + hd].m * 5793u;
            s_row[i] = qs[i * ML_HEADS + hd].n - 1;
        }
        p = pack_rows(p, qkvc + hd * D, W, 1, n, D, m_row, s_row);
        p = pack_cols(p, qkvc + H + hd * D, 1, W, D, n, ks + hd, ML_HEADS);
    }
    TOC(T_PACK, t1);
    err = run_job(J_SCORE, D, tiles(n), tiles(n), ML_HEADS, p, 0, 0);
    if (err) {
        return err;
    }
    TIC(t2);
    for (int hd = 0; hd < ML_HEADS; hd++) {
        unpack(hd, (int)tiles(n), (int)tiles(n), n, n, scores + hd * n * n, n);
    }
    TOC(T_UNPACK, t2);

    /* softmax per row; 1/(127 E) per row goes into the context row fields */
    TIC(t3);
    for (int r = 0; r < ML_HEADS * n; r++) {
        int64_t total = op_softmax(scores + r * n, n, pc + r * n, &lut);
        inv[r]        = op_recip((uint64_t)(127 * total), 15, &lut);
    }
    TOC(T_SOFTMAX, t3);

    /* context: 12 heads in one job */
    TIC(t4);
    p = in_buf;
    for (int hd = 0; hd < ML_HEADS; hd++) {
        for (int i = 0; i < n; i++) {
            m_row[i] = inv[hd * n + i].m;
            s_row[i] = inv[hd * n + i].n - 16;
        }
        p = pack_rows(p, pc + hd * n * n, n, 1, n, n, m_row, s_row);
        p = pack_cols(p, qkvc + 2 * H + hd * D, W, 1, n, D, vs + hd * D, 1);
    }
    TOC(T_PACK, t4);
    err = run_job(J_CONTEXT, (uint32_t)n, tiles(n), tiles(D), ML_HEADS, p, 0, 0);
    if (err) {
        return err;
    }
    TIC(t5);
    for (int hd = 0; hd < ML_HEADS; hd++) {
        unpack(hd, (int)tiles(n), (int)tiles(D), n, D, ctx + hd * D, H);
    }
    TOC(T_UNPACK, t5);
    return 0;
}

static int encoder_layer(int n, int l) {
    const struct layer_desc *ld = &md->layer[l];
    const int                H  = ML_HIDDEN;
    int                      err;

    err = attention(n, ld);

    if (err) {
        return err;
    }
    /* attention output: dense, residual, LayerNorm -> h1 */
    quantize_rows(ctx, n, H);
    err = linear(J_ATTN_OUT, n, H, ld->o, ld->o_len, H, h1, H);
    if (err) {
        return err;
    }
    add_rows(h1, h, n * H);
    layernorm_rows(h1, n, 1 + 2 * l);

    /* feed forward: dense, GELU, dense, residual, LayerNorm -> h */
    quantize_rows(h1, n, H);
    err = linear(J_FFN1, n, H, ld->ffn1, ld->ffn1_len, ML_INTER, ffn, ML_INTER);
    if (err) {
        return err;
    }
    TIC(t0);
    for (int i = 0; i < n * ML_INTER; i++) {
        ffn[i] = op_gelu(ffn[i], &lut);
    }
    TOC(T_GELU, t0);
    quantize_rows(ffn, n, ML_INTER);
    err = linear(J_FFN2, n, ML_INTER, ld->ffn2, ld->ffn2_len, H, h, H);
    if (err) {
        return err;
    }
    add_rows(h, h1, n * H);
    layernorm_rows(h, n, 2 + 2 * l);
    return 0;
}

static void embeddings(const uint32_t *tokens, int n) {
    TIC(t0);
    const int8_t  *wc = plat_ptr(md->word_codes);
    const uint8_t *wm = plat_ptr(md->word_m), *wn = plat_ptr(md->word_n);
    const int8_t  *pcd = plat_ptr(md->pos_codes);
    const uint8_t *pm = plat_ptr(md->pos_m), *pn = plat_ptr(md->pos_n);
    const int8_t  *tc = plat_ptr(md->type_codes);
    const uint8_t *tm = plat_ptr(md->type_m), *tn = plat_ptr(md->type_n);
    for (int i = 0; i < n; i++) {
        uint32_t      id = tokens[i];
        const int8_t *w  = wc + (uint64_t)id * ML_HIDDEN;
        const int8_t *ps = pcd + i * ML_HIDDEN;
        for (int d = 0; d < ML_HIDDEN; d++) {
            int64_t v            = rshift_round((int64_t)w[d] * wm[id], wn[id] - 16) +
                                   rshift_round((int64_t)ps[d] * pm[i], pn[i] - 16) +
                                   rshift_round((int64_t)tc[d] * tm[0], tn[0] - 16);
            h[i * ML_HIDDEN + d] = (int32_t)v;
        }
    }
    TOC(T_EMBED, t0);
    layernorm_rows(h, n, 0);
}

uint32_t ml_embed(const struct embed_cmd *cmd, struct embed_result *r) {
    res              = r;
    uint64_t t_start = plat_ticks();
    int      n       = (int)cmd->n_tokens;
    for (int i = 0; i < 16; i++) {
        r->ticks[i] = 0;
    }
    for (int i = 0; i < ML_LAYERS; i++) {
        r->layer_ticks[i] = 0;
    }
    for (int i = 0; i < J_KINDS; i++) {
        r->job_cycles[i] = r->job_ticks[i] = r->job_bytes[i] = 0;
    }
    r->jobs     = 0;
    r->n_tokens = (uint32_t)n;
    if (n < 1 || n > ML_MAX_TOKENS || cmd->db_store > DB_MAX || cmd->db_compare > DB_MAX) {
        r->status = 100;
        return r->status;
    }
    for (int i = 0; i < n; i++) {
        if (cmd->tokens[i] >= md->vocab) {
            r->status = 101;
            return r->status;
        }
    }

    embeddings(cmd->tokens, n);
    for (int l = 0; l < ML_LAYERS; l++) {
        uint64_t t        = plat_ticks();
        int      err      = encoder_layer(n, l);
        r->layer_ticks[l] = plat_ticks() - t;
        if (err) {
            r->status = (uint32_t)err;
            return r->status;
        }
    }
    TIC(t0);
    op_mean_pool(h, n, r->embedding, &lut);
    TOC(T_POOL, t0);

    int32_t *db = plat_ptr(DB_ADDR);
    if (cmd->db_store) {
        for (int d = 0; d < ML_HIDDEN; d++) {
            db[(cmd->db_store - 1) * ML_HIDDEN + d] = r->embedding[d];
        }
    }
    TIC(t1);
    for (uint32_t e = 0; e < cmd->db_compare; e++) {
        r->scores[e] = op_cosine(r->embedding, db + e * ML_HIDDEN, &lut);
    }
    TOC(T_COSINE, t1);
    r->ticks[T_TOTAL] = plat_ticks() - t_start;
    r->status         = 0;
    return 0;
}
