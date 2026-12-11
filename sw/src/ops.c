#include "ops.h"

#define HIDDEN 384

struct scale op_rsqrt(uint64_t value, int frac, const struct luts *l) {
    /* value = m * 2^e, e even, m in [1, 4) as Q.16; one Newton step on the LUT guess. */
    int     e   = ((bit_length(value) - 1) >> 1) << 1;
    int64_t m   = floor_shift((int64_t)value, e - 16);
    int64_t y   = l->rsqrt[(m >> 8) - 256];
    int64_t y2  = (y * y) >> 16;
    int64_t err = (m * y2) >> 16;
    y           = (y * ((3 << 16) - err)) >> 17;
    return (struct scale){(uint32_t)y, (e >> 1) + 16 - frac / 2};
}

struct scale op_recip(uint64_t value, int frac, const struct luts *l) {
    int     e   = bit_length(value) - 1;
    int64_t m   = floor_shift((int64_t)value, e - 16);
    int64_t y   = l->recip[(m >> 8) - 256];
    int64_t err = (m * y) >> 16;
    y           = (y * ((2 << 16) - err)) >> 16;
    return (struct scale){(uint32_t)y, e + 16 - frac};
}

struct scale op_quantize(const int32_t *x, int count, int stride, int8_t *codes,
                         const struct luts *l) {
    int64_t peak = 0;
    for (int i = 0; i < count; i++) {
        int64_t v = x[i * stride];
        v         = v < 0 ? -v : v;
        peak      = v > peak ? v : peak;
    }
    /* ScaleFormat.from_peak: m = ceil(peak / 127 * 2^n), largest n in [0, 31] with m <= 127.
     * peak / 127 = peak * ceil(2^24 / 127) * 2^-(16 + 24). */
    int64_t scaled = peak * 132105;
    int64_t mult   = 0;
    int     degree = -1;
    for (int k = 0; k < 32; k++) {
        int     s    = 40 - k;
        int64_t cand = (scaled + ((int64_t)1 << s) - 1) >> s;
        if (cand > 127) {
            break;
        }
        mult   = cand;
        degree = k;
    }
    struct scale sc;
    if (degree < 0 || mult == 0) { /* degree < 0 cannot happen for 32-bit inputs */
        sc.m = 1;
        sc.n = 31;
    }
    else {
        sc.m = (uint32_t)mult;
        sc.n = degree;
    }
    /* codes = round(x * (1/m in Q.22) * 2^-(22 + 16 - n)), clipped to [-127, 127]. */
    int64_t recip = l->recip_m[sc.m];
    int     s     = 22 + 16 - sc.n;
    for (int i = 0; i < count; i++) {
        int64_t c         = rshift_round((int64_t)x[i * stride] * recip, s);
        c                 = c < -127 ? -127 : c > 127 ? 127 : c;
        codes[i * stride] = (int8_t)c;
    }
    return sc;
}

void op_layernorm(const int32_t *x, const int32_t *gamma, const int32_t *beta, int32_t *out,
                  const struct luts *l) {
    int64_t d[HIDDEN];
    int64_t sum = 0;
    for (int i = 0; i < HIDDEN; i++) {
        sum += x[i];
    }
    int64_t peak = 0;
    for (int i = 0; i < HIDDEN; i++) {
        d[i]      = (int64_t)x[i] * HIDDEN - sum;
        int64_t a = d[i] < 0 ? -d[i] : d[i];
        peak      = a > peak ? a : peak;
    }
    int shift  = bit_length((uint64_t)peak) - 17; /* e = d >> shift fits 18 bits */
    shift      = shift < 0 ? 0 : shift;
    int64_t sq = 0;
    for (int i = 0; i < HIDDEN; i++) {
        d[i] >>= shift;
        sq += d[i] * d[i];
    }
    if (sq == 0) {
        for (int i = 0; i < HIDDEN; i++) {
            out[i] = beta[i];
        }
        return;
    }
    struct scale  inv = op_rsqrt((uint64_t)sq, 0, l);
    const int64_t lim = (1 << 17) - 1;
    for (int i = 0; i < HIDDEN; i++) {
        int64_t norm = rshift_round(d[i] * inv.m, inv.n - 17);
        norm         = norm < -lim ? -lim : norm > lim ? lim : norm;
        out[i]       = (int32_t)(rshift_round(norm * gamma[i], 17 + 10 - 16) + beta[i]);
    }
}

int64_t op_softmax(const int32_t *z, int count, int8_t *codes, const struct luts *l) {
    int32_t peak = z[0];
    for (int j = 1; j < count; j++) {
        peak = z[j] > peak ? z[j] : peak;
    }
    int64_t total = 0;
    for (int j = 0; j < count; j++) {
        /* exp(-t) = 2^-(t log2 e); log2 e = 47274 * 2^-15. */
        int64_t t       = (int64_t)peak - z[j];
        int64_t w       = rshift_round(t * 47274, 15);
        int64_t integer = w >> 16;
        int64_t frac    = w & 0xFFFF;
        int64_t e       = integer < 16 ? (int64_t)(l->exp2[rshift_round(frac, 8)] >> integer) : 0;
        total += e;
        codes[j] = (int8_t)rshift_round(e * 127, 15);
    }
    return total;
}

void op_mean_pool(const int32_t *h, int tokens, int32_t *out, const struct luts *l) {
    struct scale inv = op_recip((uint64_t)tokens, 0, l);
    for (int d = 0; d < HIDDEN; d++) {
        int64_t sum = 0;
        for (int t = 0; t < tokens; t++) {
            sum += h[t * HIDDEN + d];
        }
        out[d] = (int32_t)rshift_round(sum * inv.m, inv.n);
    }
}

static void reduce16(const int32_t *x, int64_t *r) {
    int64_t peak = 0;
    for (int i = 0; i < HIDDEN; i++) {
        int64_t a = x[i] < 0 ? -(int64_t)x[i] : x[i];
        peak      = a > peak ? a : peak;
    }
    int shift = bit_length((uint64_t)peak) - 15;
    shift     = shift < 0 ? 0 : shift;
    for (int i = 0; i < HIDDEN; i++) {
        r[i] = (int64_t)x[i] >> shift;
    }
}

int32_t op_cosine(const int32_t *a, const int32_t *b, const struct luts *l) {
    int64_t ra[HIDDEN], rb[HIDDEN];
    reduce16(a, ra);
    reduce16(b, rb);
    int64_t dot = 0, sa = 0, sb = 0;
    for (int i = 0; i < HIDDEN; i++) {
        dot += ra[i] * rb[i];
        sa += ra[i] * ra[i];
        sb += rb[i] * rb[i];
    }
    struct scale ia      = op_rsqrt((uint64_t)(sa < 1 ? 1 : sa), 0, l);
    struct scale ib      = op_rsqrt((uint64_t)(sb < 1 ? 1 : sb), 0, l);
    int64_t      partial = rshift_round(dot * ia.m, ia.n - 15);
    return (int32_t)rshift_round(partial * ib.m, ib.n);
}
