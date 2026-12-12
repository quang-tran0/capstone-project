"""Tables of the bare-metal tokenizer (sw/src/tokenizer.c) from tokenizer.json.

0x1F00_2000  struct tok_desc (sw/include/tokenizer.h)
0x2C00_0000  pieces, offsets, scores, hash table, charsmap trie and strings, grapheme ranges
"""

import base64
import json
import struct
from functools import lru_cache
from pathlib import Path

import numpy as np

TOK_DESC_ADDR = 0x1F002000
TOK_MAGIC = 0x314B4F54  # "TOK1"
TOK_ADDR = 0x2C000000
HASH_BITS = 19
DESC_FMT = "<IIQ" + "I" * 18


def tokenizer_json():
    from huggingface_hub import hf_hub_download

    from model.golden.config import MODEL_ID

    return Path(hf_hub_download(MODEL_ID, "tokenizer.json", local_files_only=True))


def fnv1a(data):
    h = 2166136261
    for b in data:
        h = ((h ^ b) * 16777619) & 0xFFFFFFFF
    return h


def _ranges(flags):
    """Sorted [lo, hi] pairs of the code points where flags is True."""
    idx = np.flatnonzero(flags)
    if idx.size == 0:
        return np.zeros(0, dtype="<u4")
    breaks = np.flatnonzero(np.diff(idx) != 1)
    lo = np.concatenate(([idx[0]], idx[breaks + 1]))
    hi = np.concatenate((idx[breaks], [idx[-1]]))
    return np.stack([lo, hi], axis=1).reshape(-1).astype("<u4")


@lru_cache
def grapheme_ranges():
    """Code points that join the previous one in an extended grapheme cluster (after a letter),
    and Extended_Pictographic code points (they join after ZWJ), from `regex`'s \\X."""
    import regex

    cluster = regex.compile(r"\X")
    extend = np.zeros(0x110000, dtype=bool)
    pict = np.zeros(0x110000, dtype=bool)
    for cp in range(0x110000):
        if 0xD800 <= cp <= 0xDFFF:
            continue
        c = chr(cp)
        extend[cp] = len(cluster.match("a" + c).group()) == 2
        if cp >= 0xA9:
            pict[cp] = len(cluster.match("\U0001f600‍" + c).group()) == 3
    return _ranges(extend), _ranges(pict)


class Segments:
    def __init__(self, addr):
        self.addr = addr
        self.segments = []

    def place(self, data):
        data = bytes(data)
        addr = self.addr
        self.segments.append((addr, data))
        self.addr += (len(data) + 63) & ~63
        return addr


def build(path=None):
    """Returns [(addr, bytes)] including the descriptor."""
    t = json.loads(Path(path or tokenizer_json()).read_text())
    model = t["model"]
    assert model["type"] == "Unigram" and not model.get("byte_fallback")
    vocab = model["vocab"]
    pieces = [p.encode() for p, _ in vocab]
    scores = np.array([s for _, s in vocab], dtype="<f8")

    offsets = np.zeros(len(pieces) + 1, dtype="<u4")
    offsets[1:] = np.cumsum([len(p) for p in pieces])
    table = np.zeros(1 << HASH_BITS, dtype="<u4")
    mask = (1 << HASH_BITS) - 1
    for i, p in enumerate(pieces):
        h = fnv1a(p) & mask
        while table[h]:
            h = (h + 1) & mask
        table[h] = i + 1

    charsmap = base64.b64decode(t["normalizer"]["precompiled_charsmap"])
    trie_size = struct.unpack("<I", charsmap[:4])[0]
    trie = charsmap[4 : 4 + trie_size]
    norm = charsmap[4 + trie_size :] + b"\0"
    extend, pict = grapheme_ranges()

    seg = Segments(TOK_ADDR)
    a_off = seg.place(offsets.tobytes())
    a_bytes = seg.place(b"".join(pieces))
    a_scores = seg.place(scores.tobytes())
    a_hash = seg.place(table.tobytes())
    a_trie = seg.place(trie)
    a_norm = seg.place(norm)
    a_ext = seg.place(extend.tobytes())
    a_pict = seg.place(pict.tobytes())

    special = {tok["content"]: tok["id"] for tok in t["added_tokens"]}
    desc = struct.pack(
        DESC_FMT,
        TOK_MAGIC,
        struct.calcsize(DESC_FMT),
        struct.unpack("<Q", struct.pack("<d", float(scores.min())))[0],
        len(pieces),
        model["unk_id"],
        special["<s>"],
        special["</s>"],
        a_off,
        a_bytes,
        a_scores,
        a_hash,
        HASH_BITS,
        max(len(p) for p in pieces),
        a_trie,
        trie_size // 4,
        a_norm,
        len(norm),
        a_ext,
        len(extend) // 2,
        a_pict,
        len(pict) // 2,
    )
    return seg.segments + [(TOK_DESC_ADDR, desc)]
