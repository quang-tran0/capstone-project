"""Model image of the bare-metal MiniLM (sw/src/minilm.c): everything the PS and the PL read
from DDR, built from the NumPy golden model so the constants are the same bits.

    0x1F00_0000  struct model_desc (sw/include/minilm.h)
    0x1F00_1000  image header: "IMG1", byte count, sha1 of all segments
    0x2000_0000  weight COL packets per layer: [Wq|Wk|Wv], Wo, W1, W2 (streamed by the DMA)
    0x2200_0000  embedding tables: INT8 codes, scale m and n per row
    0x2800_0000  LayerNorm gamma / beta (int32), LUTs (uint32)
"""

import hashlib
import struct
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from model.golden.layers.linear import Linear  # noqa: E402
from model.golden.utils.gelu import prepare_phi_lut  # noqa: E402
from model.golden.utils.int_quantize import reciprocal_m_lut  # noqa: E402
from model.golden.utils.reciprocal import prepare_reciprocal_lut  # noqa: E402
from model.golden.utils.rsqrt import prepare_rsqrt_lut  # noqa: E402
from model.golden.utils.softmax import prepare_exp2_lut  # noqa: E402
from sw.host.tpu_stream import SubJob, _col_packets, tiles  # noqa: E402

MODEL_DESC_ADDR = 0x1F000000
IMAGE_HEADER_ADDR = 0x1F001000
IMAGE_MAGIC = 0x31474D49  # "IMG1"
MODEL_MAGIC = 0x314C444D  # "MDL1"
WEIGHT_ADDR = 0x20000000
EMBED_ADDR = 0x22000000
PARAM_ADDR = 0x28000000
LAYERS, NUM_LN = 12, 25
DESC_WORDS = 2 + 4 + 9 + 5 + 2 * NUM_LN + 8 * LAYERS


class Image:
    def __init__(self):
        self.segments = []  # (addr, bytes)

    def place(self, addr, data):
        data = bytes(data)
        self.segments.append((addr, data))
        return addr + ((len(data) + 63) & ~63)

    def digest(self):
        h = hashlib.sha1()
        for addr, data in self.segments:
            h.update(struct.pack("<II", addr, len(data)))
            h.update(data)
        return h.digest()

    def size(self):
        return sum(len(d) for _, d in self.segments)


def _weight_packets(lin: Linear):
    w = lin.weight
    sub = SubJob(
        np.zeros((1, w.codes.shape[0]), np.int64),
        w.codes.raw,
        np.zeros(1),
        np.zeros(1),
        np.asarray(w.scale.m.raw).reshape(-1),
        np.asarray(w.scale.n.raw).reshape(-1),
        lin.bias.raw,
    )
    return b"".join(_col_packets(sub, tiles(w.codes.shape[1])))


def _u32(values):
    return np.asarray(values, dtype=np.int64).astype("<u4").tobytes()


def _i32(values):
    return (np.asarray(values, dtype=np.int64) & 0xFFFFFFFF).astype("<u4").tobytes()


def build(model):
    """model: model.golden.model.SentenceEmbeddingModel. Returns an Image (desc included)."""
    img = Image()

    # weights: [Wq | Wk | Wv] back to back is one job of N = 1152
    layers, addr = [], WEIGHT_ADDR
    for layer in model.layers:
        sa, ao, ff = layer.self_attention, layer.attention_output, layer.feed_forward
        entry = []
        for parts in ([sa.query, sa.key, sa.value], [ao.dense], [ff.dense1], [ff.dense2]):
            data = b"".join(_weight_packets(lin) for lin in parts)
            entry += [addr, len(data)]
            addr = img.place(addr, data)
        layers.append(entry)

    # embedding tables: codes, m, n per row
    emb, addr = [], EMBED_ADDR
    for name in ("word_embeddings", "position_embeddings", "token_type_embeddings"):
        table = model.bert_embeddings.tables[name]
        fields = []
        for data in (
            table.codes.raw.astype(np.int8).tobytes(),
            np.asarray(table.scale.m.raw).reshape(-1).astype(np.uint8).tobytes(),
            np.asarray(table.scale.n.raw).reshape(-1).astype(np.uint8).tobytes(),
        ):
            fields.append(addr)
            addr = img.place(addr, data)
        emb.append((fields, table.codes.shape[0]))

    # LayerNorm constants: embeddings, then attention / output LayerNorm of every layer
    norms = [model.bert_embeddings.layer_norm]
    for layer in model.layers:
        norms += [layer.attention_output.layer_norm, layer.feed_forward.layer_norm]
    gammas, betas, addr = [], [], PARAM_ADDR
    for ln in norms:
        gammas.append(addr)
        addr = img.place(addr, _i32(ln.gamma.raw))
        betas.append(addr)
        addr = img.place(addr, _i32(ln.beta.raw))

    luts = []
    for table in (
        prepare_rsqrt_lut(),
        prepare_reciprocal_lut(),
        prepare_exp2_lut(),
        prepare_phi_lut(),
        reciprocal_m_lut(),
    ):
        luts.append(addr)
        addr = img.place(addr, _u32(table.raw))

    (word, vocab), (pos, max_pos), (typ, type_vocab) = emb
    desc = (
        [MODEL_MAGIC, 4 * DESC_WORDS, vocab, max_pos, type_vocab, 0]
        + word
        + pos
        + typ
        + luts
        + gammas
        + betas
        + [v for entry in layers for v in entry]
    )
    assert len(desc) == DESC_WORDS, len(desc)
    img.place(MODEL_DESC_ADDR, _u32(desc))
    return img


MAX_SEGMENTS = 160
CMD_SYNC = 1
SYNC_CHECKSUM_ERROR = 0xFFFFFFEC  # -20 from the runner: DDR does not hold the image


def checksum(segments):
    """sum(word_i * (2 i + 1)) mod 2^64 over the 64-bit little-endian words of every segment
    (zero-padded to 8 bytes), i counted across segments; the runner computes the same."""
    total, index = 0, 0
    for _, data in segments:
        data = data + bytes(-len(data) % 8)
        words = np.frombuffer(data, dtype="<u8")
        weights = np.arange(index, index + words.size, dtype=np.uint64) * np.uint64(2) + np.uint64(
            1
        )
        with np.errstate(over="ignore"):
            total = (total + int((words * weights).sum(dtype=np.uint64))) & (2**64 - 1)
        index += words.size
    return total


def header(img):
    """struct image_header (sw/include/minilm.h)."""
    segs = [(a, len(d)) for a, d in img.segments if a != IMAGE_HEADER_ADDR]
    if len(segs) > MAX_SEGMENTS:
        raise ValueError("too many image segments")
    flat = [v for s in segs for v in s] + [0] * (2 * (MAX_SEGMENTS - len(segs)))
    return (
        struct.pack("<II", IMAGE_MAGIC, img.size())
        + img.digest()
        + struct.pack(f"<IIIQ{2 * MAX_SEGMENTS}I", len(segs), 0, 0, checksum(img.segments), *flat)
    )


def upload(board, img, force=False):
    """Writes the image unless the board's header says it already holds it."""
    head = header(img)
    if not force and board.read(IMAGE_HEADER_ADDR, 28) == head[:28]:
        return False
    board.write32(IMAGE_HEADER_ADDR, 0)
    for addr, data in sorted(img.segments, key=lambda s: -len(s[1])):
        board.write(addr, data)
    board.write(IMAGE_HEADER_ADDR, head)
    return True


def ensure(board, img, log=print):
    """Image in DDR and accepted by the runner (CMD_SYNC checks the checksum of every segment,
    so a stale DDR after a board reset is caught). Returns the CMD_SYNC answer (0 = ready)."""
    import time

    t0 = time.time()
    wrote = upload(board, img)
    r = board.command(CMD_SYNC)["done"]
    if r == SYNC_CHECKSUM_ERROR and not wrote:
        log("DDR content does not match the image: writing it again")
        wrote = upload(board, img, force=True)
        r = board.command(CMD_SYNC)["done"]
    log(
        f"model image {img.size() / 1e6:.1f} MB: "
        + (f"written in {time.time() - t0:.0f} s" if wrote else "already in DDR, checksum ok")
    )
    return r


def write_file(img, path, base):
    """Flat file of [base, end) for the host test (sw/host/minilm_host.c)."""
    end = max(a + len(d) for a, d in img.segments)
    buf = bytearray(end - base)
    for addr, data in img.segments:
        buf[addr - base : addr - base + len(data)] = data
    Path(path).write_bytes(buf)
