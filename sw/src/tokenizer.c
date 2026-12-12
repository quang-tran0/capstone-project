/* See tokenizer.h. Uses double precision like `tokenizers` (Unigram scores are f64), so this
 * file is built with the FP unit enabled. */
#include "tokenizer.h"
#include "minilm.h"

#define MAX_TEXT 4096
#define MAX_NORM (4 * MAX_TEXT)

static const struct tok_desc *td;
static const uint32_t        *offsets, *hash, *trie, *extend, *pict;
static const uint8_t         *bytes, *norm;
static const double          *scores;
static double                 unk_score;
static uint32_t               hash_mask;

static char normalized[MAX_NORM + 8];
static struct node {
    double  score;
    int32_t start; /* -1: not reached */
    int32_t id;
} lattice[MAX_NORM + 8];

int tok_init(const struct tok_desc *desc) {
    if (desc->magic != TOK_MAGIC || desc->size != sizeof(struct tok_desc)) {
        return -1;
    }
    td        = desc;
    offsets   = plat_ptr(desc->piece_offsets);
    bytes     = plat_ptr(desc->piece_bytes);
    scores    = plat_ptr(desc->scores);
    hash      = plat_ptr(desc->hash);
    trie      = plat_ptr(desc->trie);
    norm      = plat_ptr(desc->norm);
    extend    = plat_ptr(desc->extend);
    pict      = plat_ptr(desc->pict);
    hash_mask = (1u << desc->hash_bits) - 1u;
    union {
        uint64_t u;
        double   d;
    } min     = {desc->min_score_bits};
    unk_score = min.d - 10.0; /* kUnkPenalty */
    return 0;
}

const char *tok_piece(uint32_t id, int *len) {
    *len = (int)(offsets[id + 1] - offsets[id]);
    return (const char *)bytes + offsets[id];
}

/* ---------------- UTF-8 ---------------- */

/* Length of the UTF-8 sequence at s (1 for an invalid byte) and its code point. */
static int utf8_char(const uint8_t *s, int len, uint32_t *cp) {
    uint8_t c = s[0];
    int     n = c < 0x80 ? 1 : (c >> 5) == 6 ? 2 : (c >> 4) == 14 ? 3 : (c >> 3) == 30 ? 4 : 0;
    if (n == 0 || n > len) {
        *cp = 0xFFFD;
        return 1;
    }
    uint32_t v = n == 1 ? c : c & (0x7F >> n);
    for (int i = 1; i < n; i++) {
        if ((s[i] & 0xC0) != 0x80) {
            *cp = 0xFFFD;
            return 1;
        }
        v = (v << 6) | (s[i] & 0x3F);
    }
    *cp = v;
    return n;
}

static int in_ranges(const uint32_t *r, uint32_t n, uint32_t cp) {
    uint32_t lo = 0, hi = n;
    while (lo < hi) {
        uint32_t mid = (lo + hi) / 2;
        if (cp < r[2 * mid]) {
            hi = mid;
        }
        else if (cp > r[2 * mid + 1]) {
            lo = mid + 1;
        }
        else {
            return 1;
        }
    }
    return 0;
}

static int is_space(uint32_t c) {
    return (c >= 0x09 && c <= 0x0D) || c == 0x20 || c == 0x85 || c == 0xA0 || c == 0x1680 ||
           (c >= 0x2000 && c <= 0x200A) || c == 0x2028 || c == 0x2029 || c == 0x202F ||
           c == 0x205F || c == 0x3000;
}

/* Bytes of the grapheme cluster at s. */
static int grapheme(const uint8_t *s, int len) {
    uint32_t cp;
    int      n = utf8_char(s, len, &cp);
    if (cp == '\r' && n < len && s[n] == '\n') {
        return 2;
    }
    if (cp < 0x20 || (cp >= 0x7F && cp < 0xA0)) {
        return n; /* controls stand alone */
    }
    int      ri   = cp >= 0x1F1E6 && cp <= 0x1F1FF;
    uint32_t prev = cp;
    while (n < len) {
        uint32_t c;
        int      m = utf8_char(s + n, len - n, &c);
        if (in_ranges(extend, td->n_extend, c) ||
            (prev == 0x200D && in_ranges(pict, td->n_pict, c)) ||
            (ri == 1 && c >= 0x1F1E6 && c <= 0x1F1FF)) {
            ri   = ri == 1 ? 2 : 0;
            prev = c;
            n += m;
            continue;
        }
        break;
    }
    return n;
}

/* ---------------- normalizer: darts-clone common prefix search ---------------- */

static uint32_t d_offset(uint32_t u) {
    return (u >> 10) << ((u & (1u << 9)) >> 6);
}

/* Value of the shortest key that is a prefix of s, or -1 (spm_precompiled transform()). */
static int32_t charsmap_first(const uint8_t *s, int len) {
    uint32_t pos = d_offset(trie[0]);
    for (int i = 0; i < len; i++) {
        pos ^= s[i];
        if (pos >= td->trie_units) {
            return -1;
        }
        uint32_t unit = trie[pos];
        if ((unit & ((1u << 31) | 0xFFu)) != s[i]) {
            return -1;
        }
        pos ^= d_offset(unit);
        if ((unit >> 8) & 1u) {
            return (int32_t)(trie[pos] & 0x7FFFFFFFu);
        }
    }
    return -1;
}

static int append_norm(int out, int32_t index) {
    for (const uint8_t *p = norm + index; *p && out < MAX_NORM; p++) {
        normalized[out++] = (char)*p;
    }
    return out;
}

static int normalize(const uint8_t *s, int len) {
    int out = 0;
    for (int i = 0; i < len && out < MAX_NORM - 8;) {
        int     g = grapheme(s + i, len - i);
        int32_t v = g < 6 ? charsmap_first(s + i, g) : -1;
        if (v >= 0) {
            out = append_norm(out, v);
        }
        else {
            for (int j = 0; j < g;) {
                uint32_t cp;
                int      n = utf8_char(s + i + j, g - j, &cp);
                int32_t  w = charsmap_first(s + i + j, n);
                if (w >= 0) {
                    out = append_norm(out, w);
                }
                else if (cp == 0xFFFD && n == 1) {
                    /* invalid byte: U+FFFD, like a lossy UTF-8 decode */
                    normalized[out++] = (char)0xEF;
                    normalized[out++] = (char)0xBF;
                    normalized[out++] = (char)0xBD;
                }
                else {
                    for (int k = 0; k < n; k++) {
                        normalized[out++] = (char)s[i + j + k];
                    }
                }
                j += n;
            }
        }
        i += g;
    }
    return out;
}

/* ---------------- Unigram ---------------- */

static uint32_t fnv1a(const uint8_t *s, int len) {
    uint32_t h = 2166136261u;
    for (int i = 0; i < len; i++) {
        h = (h ^ s[i]) * 16777619u;
    }
    return h;
}

/* Id of the piece s[0..len), or -1. */
static int32_t piece_id(const uint8_t *s, int len) {
    for (uint32_t h = fnv1a(s, len) & hash_mask;; h = (h + 1) & hash_mask) {
        uint32_t e = hash[h];
        if (e == 0) {
            return -1;
        }
        uint32_t id = e - 1, o = offsets[id], n = offsets[id + 1] - o;
        if ((int)n == len) {
            int k = 0;
            while (k < len && bytes[o + k] == s[k]) {
                k++;
            }
            if (k == len) {
                return (int32_t)id;
            }
        }
    }
}

/* Viterbi over one pre-token s[0..len); appends ids. Returns the new count. */
static int unigram(const uint8_t *s, int len, uint32_t *ids, int count, int max) {
    for (int i = 0; i <= len; i++) {
        lattice[i].start = -1;
        lattice[i].score = 0.0;
    }
    lattice[0].start = 0;
    for (int start = 0; start < len;) {
        uint32_t cp;
        int      mblen  = utf8_char(s + start, len - start, &cp);
        double   base   = lattice[start].score;
        int      single = 0;
        int      lim = len - start < (int)td->max_piece_len ? len - start : (int)td->max_piece_len;
        for (int n = 1; n <= lim; n++) {
            int32_t id = piece_id(s + start, n);
            if (id < 0) {
                continue;
            }
            struct node *t = &lattice[start + n];
            double       c = scores[id] + base;
            if (t->start < 0 || c > t->score) {
                t->score = c;
                t->start = start;
                t->id    = id;
            }
            if (n == mblen) {
                single = 1;
            }
        }
        if (!single) {
            struct node *t = &lattice[start + mblen];
            double       c = unk_score + base;
            if (t->start < 0 || c > t->score) {
                t->score = c;
                t->start = start;
                t->id    = (int32_t)td->unk_id;
            }
        }
        start += mblen;
    }
    /* backtrack; consecutive unknown pieces become one <unk> */
    static uint32_t path[MAX_NORM];
    int             n = 0;
    for (int end = len; end > 0 && n < (int)(sizeof path / sizeof path[0]);) {
        const struct node *nd = &lattice[end];
        uint32_t           id = (uint32_t)nd->id;
        if (!(id == td->unk_id && n > 0 && path[n - 1] == td->unk_id)) {
            path[n++] = id;
        }
        end = nd->start;
    }
    while (n > 0 && count < max) {
        ids[count++] = path[--n];
    }
    return count;
}

int tok_encode(const char *text, int len, uint32_t *ids, int max) {
    if (!td || max < 2 || len > MAX_TEXT) {
        return -1;
    }
    int total    = normalize((const uint8_t *)text, len);
    int count    = 0;
    ids[count++] = td->bos_id;
    /* WhitespaceSplit, then "▁" (E2 96 81) before every word; a word is split again before
     * every "▁" it contains (Metaspace, MergedWithNext). */
    static uint8_t word[MAX_NORM + 8];
    const uint8_t *s = (const uint8_t *)normalized;
    for (int i = 0; i < total && count < max - 1;) {
        uint32_t cp;
        int      n = utf8_char(s + i, total - i, &cp);
        if (is_space(cp)) {
            i += n;
            continue;
        }
        int end = i;
        while (end < total) {
            int m = utf8_char(s + end, total - end, &cp);
            if (is_space(cp)) {
                break;
            }
            end += m;
        }
        int wl = 0;
        if (!(end - i >= 3 && s[i] == 0xE2 && s[i + 1] == 0x96 && s[i + 2] == 0x81)) {
            word[wl++] = 0xE2;
            word[wl++] = 0x96;
            word[wl++] = 0x81;
        }
        for (int k = i; k < end; k++) {
            word[wl++] = s[k];
        }
        int seg = 0;
        for (int k = 3; k <= wl; k++) {
            if (k == wl ||
                (k + 2 < wl && word[k] == 0xE2 && word[k + 1] == 0x96 && word[k + 2] == 0x81)) {
                count = unigram(word + seg, k - seg, ids, count, max - 1);
                seg   = k;
            }
        }
        i = end;
    }
    /* <unk> runs that span two pre-tokens stay separate, as in tokenizers */
    ids[count++] = td->eos_id;
    return count;
}
