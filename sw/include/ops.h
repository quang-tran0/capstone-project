/* Integer operators of the MiniLM model that run on the PS, bit exact with the NumPy golden
 * model (model/golden). Pure functions on arrays; no board dependency, so they also build on
 * the host for testing (sw/host/test_ops.py).
 *
 * Q.16 tensors are int32. Scales are m * 2^-n.
 */
#ifndef OPS_H
#define OPS_H

#include <stdint.h>

struct scale {
    uint32_t m;
    int32_t  n;
};

/* ROMs, built offline by the host from the NumPy model (sw/host/model_image.py). */
struct luts {
    const uint32_t *rsqrt;   /* 768 entries, 1/sqrt(m), m in [1, 4) */
    const uint32_t *recip;   /* 256 entries, 1/m, m in [1, 2) */
    const uint32_t *exp2;    /* 257 entries, 2^-f, Q.15 */
    const uint32_t *phi;     /* 1024 entries, Phi(x) on [-8, 8), Q.15 */
    const uint32_t *recip_m; /* 128 entries, 1/m in Q.22 */
};

/* Fixed.round_shift: shift right rounding half up; a negative shift is a left shift. */
static inline int64_t rshift_round(int64_t v, int s) {
    if (s > 0) {
        return (v + ((int64_t)1 << (s - 1))) >> s;
    }
    return v * ((int64_t)1 << -s);
}

/* Fixed.floor_shift. */
static inline int64_t floor_shift(int64_t v, int s) {
    if (s > 0) {
        return v >> s;
    }
    return v * ((int64_t)1 << -s);
}

static inline int bit_length(uint64_t v) {
    return v ? 64 - __builtin_clzll(v) : 0;
}

/* utils/rsqrt.py, utils/reciprocal.py: value is raw with `frac` fraction bits, > 0. */
struct scale op_rsqrt(uint64_t value, int frac, const struct luts *l);
struct scale op_recip(uint64_t value, int frac, const struct luts *l);

/* utils/int_quantize.py quantize(): one slice of `count` Q.16 values, `stride` apart.
 * Writes INT8 codes with the same stride. Returns the scale. */
struct scale op_quantize(const int32_t *x, int count, int stride, int8_t *codes,
                         const struct luts *l);

/* layers/int_layer_norm.py: one vector of 384 values (any fraction) -> Q.16. */
void op_layernorm(const int32_t *x, const int32_t *gamma, const int32_t *beta, int32_t *out,
                  const struct luts *l);

/* utils/softmax.py: one row of Q.16 scores, all keys valid. Writes INT8 codes and returns
 * the row total E (Q.15). */
int64_t op_softmax(const int32_t *z, int count, int8_t *codes, const struct luts *l);

/* utils/gelu.py: Q.16 -> Q.16. */
static inline int32_t op_gelu(int32_t x, const struct luts *l) {
    int64_t a = rshift_round(x, 10) + 512;
    a         = a < 0 ? 0 : a > 1023 ? 1023 : a;
    return (int32_t)rshift_round((int64_t)x * l->phi[a], 15);
}

/* layers/mean_pooling.py over `tokens` rows of 384 Q.16 values, all tokens valid. */
void op_mean_pool(const int32_t *h, int tokens, int32_t *out, const struct luts *l);

/* utils/similarity.py cosine_fixed: Q.15 cosine of two 384-value Q.16 embeddings. */
int32_t op_cosine(const int32_t *a, const int32_t *b, const struct luts *l);

#endif
