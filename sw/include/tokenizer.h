/* Tokenizer of paraphrase-multilingual-MiniLM-L12-v2 (XLM-R SentencePiece Unigram), as the
 * HuggingFace `tokenizers` library runs it (tokenizer.json):
 *   normalizer   Precompiled charsmap (SentencePiece nmt_nfkc), applied per grapheme
 *   pre-token.   WhitespaceSplit, then Metaspace ("▁" prepended to every word)
 *   model        Unigram, Viterbi over the piece scores, unknown pieces fused
 *   post-proc.   <s> ... </s>
 * The tables are built by the host (sw/host/tokenizer_image.py) and described by tok_desc.
 * Grapheme clusters are approximated (base + Extend/SpacingMark/ZWJ, emoji ZWJ sequences,
 * regional indicator pairs; no Hangul jamo or Prepend rules).
 */
#ifndef TOKENIZER_H
#define TOKENIZER_H

#include <stdint.h>

#define TOK_DESC_ADDR 0x1F002000u
#define TOK_MAGIC     0x314B4F54u /* "TOK1" */

struct tok_desc {
    uint32_t magic, size;
    uint64_t min_score_bits; /* double: lowest piece score */
    uint32_t n_pieces, unk_id, bos_id, eos_id;
    uint32_t piece_offsets; /* uint32[n_pieces + 1] into piece_bytes */
    uint32_t piece_bytes;
    uint32_t scores;          /* double[n_pieces] */
    uint32_t hash, hash_bits; /* uint32[1 << hash_bits]: piece id + 1, FNV-1a, linear probing */
    uint32_t max_piece_len;
    uint32_t trie, trie_units; /* darts-clone double array of the charsmap */
    uint32_t norm, norm_len;   /* NUL-terminated replacement strings */
    uint32_t extend, n_extend; /* uint32 pairs [lo, hi]: code points that join the previous one */
    uint32_t pict, n_pict;     /* uint32 pairs: Extended_Pictographic (emoji ZWJ sequences) */
};

int tok_init(const struct tok_desc *desc);

/* Text (UTF-8, `len` bytes) -> token ids with <s> and </s>, at most `max` ids (truncated like
 * HuggingFace: the text part is cut to max - 2). Returns the number of ids, or -1. */
int tok_encode(const char *text, int len, uint32_t *ids, int max);

/* The piece of a token id (not NUL-terminated); length in *len. */
const char *tok_piece(uint32_t id, int *len);

#endif
