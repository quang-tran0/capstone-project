"""T09: prove that gemm_job reproduces every matrix product of the golden model.

Runs the NumPy model on real sentences (all 12 layers) and recomputes, with
gemm_job and the fused row/column fields, every Linear output (Q, K, V,
attention dense, FFN dense1, dense2), every attention score and every context.
Each result must equal the model bit for bit. Also reports the range of every
field, to check the widths of the job registers.

    python -m model.golden.check_gemm_job          (from the repository root)
    python -m model.golden.check_gemm_job \
        --export hw/testcases/rescale_unit/vectors/rescale_vectors.txt

--export also writes PER_KIND random elements of every job type (acc, fields,
bias, expected result) as test vectors for the rescale_unit RTL (T12).
"""

import argparse
import sys
from collections import defaultdict
from pathlib import Path

import numpy as np

from .config import DEFAULT_TEXT, HEAD_DIM, MODEL_ID, MODEL_PATH, NUM_HEADS
from .gemm_job import context_fields, gemm_job, linear_fields, score_fields
from .layers import linear as linear_module
from .layers import self_attention as attention_module
from .model import SentenceEmbeddingModel
from .utils.fixed import FRAC_BITS

SENTENCES = [
    DEFAULT_TEXT,
    "Hợp đồng bị vô hiệu khi nào?",
    "The systolic array computes INT8 matrix products and rescales them to Q.16.",
]


class Stats:
    def __init__(self):
        self.jobs = defaultdict(int)
        self.elements = defaultdict(int)
        self.mismatches = defaultdict(int)
        self.overflows = defaultdict(int)
        self.ranges = defaultdict(lambda: [np.inf, -np.inf])

    def field(self, name, value):
        value = np.asarray(value)
        if value.size:
            r = self.ranges[name]
            r[0] = min(r[0], value.min())
            r[1] = max(r[1], value.max())

    def record(self, kind, c, overflow, expected, fields):
        self.jobs[kind] += 1
        self.elements[kind] += c.size
        self.mismatches[kind] += int(np.count_nonzero(c != expected))
        self.overflows[kind] += int(np.count_nonzero(overflow))
        for name in ("m_row", "s_row", "m_col", "n_col"):
            self.field(f"{kind}.{name}", fields[name])
        shift = np.asarray(fields["s_row"]).reshape(-1, 1) + np.asarray(fields["n_col"]).reshape(
            1, -1
        )
        self.field(f"{kind}.shift", shift)


STATS = Stats()


class Exporter:
    """Random sample of real job elements: acc, m_row, s_row, m_col, n_col, bias, c, overflow."""

    def __init__(self, per_kind=0, seed=7):
        self.per_kind = per_kind
        self.rng = np.random.default_rng(seed)
        self.rows = defaultdict(list)

    def add(self, kind, a, b, fields, c, overflow):
        if self.per_kind == 0:
            return
        acc = np.asarray(a, dtype=np.int64) @ np.asarray(b, dtype=np.int64)
        take = max(1, self.per_kind // 48)  # spread over layers and heads
        for _ in range(take):
            i = self.rng.integers(acc.shape[0])
            j = self.rng.integers(acc.shape[1])
            bias = 0 if fields["bias"] is None else int(np.asarray(fields["bias"])[j])
            self.rows[kind].append(
                (
                    int(acc[i, j]),
                    int(fields["m_row"][i]),
                    int(fields["s_row"][i]),
                    int(fields["m_col"][j]),
                    int(fields["n_col"][j]),
                    bias,
                    int(c[i, j]),
                    int(overflow[i, j]),
                )
            )

    def write(self, path):
        lines = [
            "// acc m_row s_row m_col n_col bias c overflow  (hex, two's complement;",
            "// acc/bias/c 32 bits, m_row 20, s_row 7, m_col 7, n_col 5) -- check_gemm_job.py",
        ]
        count = 0
        for kind, rows in self.rows.items():
            lines.append(f"// {kind}: {min(len(rows), self.per_kind)} elements")
            for acc, m_row, s_row, m_col, n_col, bias, c, ovf in rows[: self.per_kind]:
                lines.append(
                    f"{acc & 0xFFFFFFFF:08x} {m_row:05x} {s_row & 0x7F:02x} {m_col:02x} "
                    f"{n_col:02x} {bias & 0xFFFFFFFF:08x} {c & 0xFFFFFFFF:08x} {ovf:x}"
                )
                count += 1
        Path(path).parent.mkdir(parents=True, exist_ok=True)
        Path(path).write_text("\n".join(lines) + "\n")
        print(f"exported {count} vectors to {path}")


EXPORT = Exporter()


class TileExporter:
    """Whole N x N output tiles (gemm_tile test vectors, T14): A and B beats, fields, result.

    Rows / columns missing at the edge of a job are padded with zero codes and zero
    fields, as on the PL (spec, Padding); the expected result of the padded tile is
    recomputed with gemm_job.
    """

    def __init__(self, tiles_per_kind=0, n=16, seed=11):
        self.tiles_per_kind = tiles_per_kind
        self.n = n
        self.rng = np.random.default_rng(seed)
        self.tiles = defaultdict(list)

    def add(self, kind, a, b, fields):
        if len(self.tiles[kind]) >= self.tiles_per_kind:
            return
        if self.rng.random() > 0.3 and self.tiles[kind]:  # spread over layers / heads
            return
        n = self.n
        a = np.asarray(a, dtype=np.int64)
        b = np.asarray(b, dtype=np.int64)
        rt = self.rng.integers(-(-a.shape[0] // n))
        ct = self.rng.integers(-(-b.shape[1] // n))
        rows = slice(rt * n, min((rt + 1) * n, a.shape[0]))
        cols = slice(ct * n, min((ct + 1) * n, b.shape[1]))
        m, c = rows.stop - rows.start, cols.stop - cols.start

        def pad(v, length, axis_len):
            out = np.zeros(axis_len, dtype=np.int64)
            out[:length] = v
            return out

        ta = np.zeros((n, a.shape[1]), dtype=np.int64)
        ta[:m] = a[rows]
        tb = np.zeros((b.shape[0], n), dtype=np.int64)
        tb[:, :c] = b[:, cols]
        bias = None if fields["bias"] is None else np.asarray(fields["bias"])[cols]
        tile = dict(
            kind=kind,
            k=a.shape[1],
            m_row=pad(np.asarray(fields["m_row"])[rows], m, n),
            s_row=pad(np.asarray(fields["s_row"])[rows], m, n),
            m_col=pad(np.asarray(fields["m_col"])[cols], c, n),
            n_col=pad(np.asarray(fields["n_col"])[cols], c, n),
            bias=pad(0 if bias is None else bias, c, n),
            a=ta,
            b=tb,
            rows=m,
            cols=c,
        )
        tile["c"], tile["overflow"] = gemm_job(
            ta, tb, tile["m_row"], tile["s_row"], tile["m_col"], tile["n_col"], tile["bias"]
        )
        self.tiles[kind].append(tile)

    def write(self, path):
        lines = [
            "// gemm_tile vectors (check_gemm_job.py --export-tiles). Per tile:",
            "//   TILE <kind> <K> <rows> <cols>     rows/cols: real size before padding",
            "//   R <m_row> <s_row>                 x N   (hex, s_row 7-bit two's complement)",
            "//   C <m_col> <n_col> <bias>          x N   (bias 32-bit two's complement)",
            "//   A <lane 0> .. <lane N-1>          x K   beat k = A[0..N-1][k], 8-bit hex",
            "//   B <lane 0> .. <lane N-1>          x K   beat k = B[k][0..N-1]",
            "//   E <C[i][0]> .. <C[i][N-1]> <ovf>  x N   result row i, overflow mask (bit j)",
        ]
        count = 0
        for kind, tiles in self.tiles.items():
            for t in tiles:
                lines.append(f"TILE {kind} {t['k']} {t['rows']} {t['cols']}")
                for i in range(self.n):
                    lines.append(f"R {t['m_row'][i]:05x} {t['s_row'][i] & 0x7F:02x}")
                for j in range(self.n):
                    lines.append(
                        f"C {t['m_col'][j]:02x} {t['n_col'][j]:02x} {t['bias'][j] & 0xFFFFFFFF:08x}"
                    )
                for k in range(t["k"]):
                    lines.append("A " + " ".join(f"{v & 0xFF:02x}" for v in t["a"][:, k]))
                for k in range(t["k"]):
                    lines.append("B " + " ".join(f"{v & 0xFF:02x}" for v in t["b"][k, :]))
                for i in range(self.n):
                    mask = sum(1 << j for j in range(self.n) if t["overflow"][i, j])
                    lines.append(
                        "E " + " ".join(f"{v & 0xFFFFFFFF:08x}" for v in t["c"][i]) + f" {mask:04x}"
                    )
                count += 1
        Path(path).parent.mkdir(parents=True, exist_ok=True)
        Path(path).write_text("\n".join(lines) + "\n")
        print(f"exported {count} tiles to {path}")


TILES = TileExporter()


LINEAR_KINDS = {
    "attention.self.query": "query",
    "attention.self.key": "key",
    "attention.self.value": "value",
    "attention.output.dense": "attn_out",
    "intermediate.dense": "ffn1",
    "output.dense": "ffn2",
}


def _kind(name):
    """'3.intermediate.dense' -> 'ffn1'."""
    return LINEAR_KINDS[name.split(".", 1)[1]]


def install_checks():
    original_forward = linear_module.Linear.forward_quantized

    def checked_forward(self, x):
        output = original_forward(self, x)
        k = x.codes.shape[-1]
        fields = linear_fields(x, self.weight, self.bias)
        fields = {n: (v.reshape(-1) if v is not None else None) for n, v in fields.items()}
        c, overflow = gemm_job(x.codes.raw.reshape(-1, k), self.weight.codes.raw, **fields)
        STATS.record(_kind(self.name), c, overflow, output.raw.reshape(c.shape), fields)
        EXPORT.add(
            _kind(self.name), x.codes.raw.reshape(-1, k), self.weight.codes.raw, fields, c, overflow
        )
        TILES.add(_kind(self.name), x.codes.raw.reshape(-1, k), self.weight.codes.raw, fields)
        return output

    linear_module.Linear.forward_quantized = checked_forward

    # Capture the quantized Q, K, V, the probabilities and 1/(127 E) of each call.
    capture = {}
    original_quantize = attention_module.quantize
    original_softmax = attention_module.softmax_fixed
    original_reciprocal = attention_module.reciprocal_fixed

    def quantize(*args, **kwargs):
        result = original_quantize(*args, **kwargs)
        capture.setdefault("quantized", []).append(result)
        return result

    def softmax_fixed(*args, **kwargs):
        probabilities, total = original_softmax(*args, **kwargs)
        capture["probabilities"] = probabilities
        return probabilities, total

    def reciprocal_fixed(*args, **kwargs):
        result = original_reciprocal(*args, **kwargs)
        capture["inverse_total"] = result
        return result

    attention_module.quantize = quantize
    attention_module.softmax_fixed = softmax_fixed
    attention_module.reciprocal_fixed = reciprocal_fixed

    original_call = attention_module.SelfAttention.__call__

    def checked_call(self, hidden_states, attention_mask=None):
        capture.clear()
        context = original_call(self, hidden_states, attention_mask)
        _, q, k, v = capture["quantized"]  # x, then Q, K, V per head
        probabilities = capture["probabilities"]
        inverse_total = capture["inverse_total"]
        out = self.layers_output
        scores = np.rint(out[f"{self.prefix}.scores"] * (1 << FRAC_BITS)).astype(np.int64)
        batch, seq = hidden_states.shape[:2]
        expected_context = (
            np.rint(out[f"{self.prefix}.output"] * (1 << FRAC_BITS))
            .astype(np.int64)
            .reshape(batch, seq, NUM_HEADS, HEAD_DIM)
            .transpose(0, 2, 1, 3)
        )

        sf = score_fields(q.scale, k.scale)
        cf = context_fields(inverse_total, v.scale)
        for b in range(batch):
            for h in range(NUM_HEADS):
                fields = {
                    n: (np.asarray(val)[b, h].reshape(-1) if val is not None else None)
                    for n, val in sf.items()
                }
                c, overflow = gemm_job(q.codes.raw[b, h], k.codes.raw[b, h].T, **fields)
                STATS.record("score", c, overflow, scores[b, h], fields)
                EXPORT.add("score", q.codes.raw[b, h], k.codes.raw[b, h].T, fields, c, overflow)
                TILES.add("score", q.codes.raw[b, h], k.codes.raw[b, h].T, fields)

                fields = {
                    n: (np.asarray(val)[b, h].reshape(-1) if val is not None else None)
                    for n, val in cf.items()
                }
                c, overflow = gemm_job(probabilities.raw[b, h], v.codes.raw[b, h], **fields)
                STATS.record("context", c, overflow, expected_context[b, h], fields)
                EXPORT.add(
                    "context", probabilities.raw[b, h], v.codes.raw[b, h], fields, c, overflow
                )
                TILES.add("context", probabilities.raw[b, h], v.codes.raw[b, h], fields)
        return context

    attention_module.SelfAttention.__call__ = checked_call


def tokenize():
    from transformers import AutoTokenizer

    tokenizer = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    batches = [tokenizer(s, return_tensors="np") for s in SENTENCES]
    # One padded batch of two sentences, to cover masked tokens.
    batches.append(tokenizer(SENTENCES[:2], return_tensors="np", padding=True))
    return batches


def synthetic_check(trials=200, seed=1):
    """Random jobs over the whole shift range s in [-16, 61] (real data only uses
    3..27), against the model's own Scale.rescale. Returns the mismatch count."""
    from .hwtypes import Fixed, Scale

    rng = np.random.default_rng(seed)
    mismatches = 0
    for t in range(trials):
        m_size, k_size, n_size = rng.integers(1, 17, size=3)
        small = t % 2 == 0  # small values exercise left shifts
        code = 3 if small else 127
        a = rng.integers(-code, code + 1, size=(m_size, k_size))
        b = rng.integers(-code, code + 1, size=(k_size, n_size))
        m_row = rng.integers(0, 8 if small else 1 << 20, size=m_size)
        s_row = rng.integers(-16, 1 if small else 30, size=m_size)
        m_col = rng.integers(0, 8 if small else 128, size=n_size)
        n_col = rng.integers(0, 32, size=n_size)
        s_row = np.maximum(s_row, -16 - n_col.min())  # keep s >= -16
        bias = rng.integers(-(1 << 20), 1 << 20, size=n_size)

        c, _ = gemm_job(a, b, m_row, s_row, m_col, n_col, bias)
        acc = Fixed(a @ b, 32)
        scale = Scale(
            Fixed(m_row[:, None] * m_col[None, :], 28, signed=False),
            Fixed(s_row[:, None] + n_col[None, :] + FRAC_BITS, 7, signed=False),
        )
        expected = scale.rescale(acc, FRAC_BITS).raw + bias[None, :]
        mismatches += int(np.count_nonzero(c != expected))
    print(f"synthetic: {trials} random jobs, shift -16..61, {mismatches} mismatches")
    return mismatches


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--export", help="write rescale_unit test vectors to this file")
    parser.add_argument("--per-kind", type=int, default=500, help="vectors per job type")
    parser.add_argument("--export-tiles", help="write gemm_tile test vectors to this file")
    parser.add_argument("--tiles-per-kind", type=int, default=2, help="tiles per job type")
    args = parser.parse_args()
    if args.export:
        EXPORT.per_kind = args.per_kind
    if args.export_tiles:
        TILES.tiles_per_kind = args.tiles_per_kind

    synthetic_failures = synthetic_check()
    install_checks()
    model = SentenceEmbeddingModel(MODEL_PATH, trace=True)
    for inputs in tokenize():
        model(
            inputs["input_ids"],
            attention_mask=inputs["attention_mask"],
            token_type_ids=inputs.get("token_type_ids"),
        )

    print(f"{'job':8} {'jobs':>6} {'elements':>10} {'mismatch':>9} {'overflow':>9}")
    for kind in STATS.jobs:
        print(
            f"{kind:8} {STATS.jobs[kind]:6} {STATS.elements[kind]:10} "
            f"{STATS.mismatches[kind]:9} {STATS.overflows[kind]:9}"
        )
    print("\nfield ranges (min .. max)")
    for name, (low, high) in STATS.ranges.items():
        print(f"  {name:16} {int(low):>9} .. {int(high)}")

    failed = sum(STATS.mismatches.values()) + synthetic_failures
    if args.export and failed == 0:
        EXPORT.write(args.export)
    if args.export_tiles and failed == 0:
        TILES.write(args.export_tiles)
    print("\nRESULT:", "PASS, bit exact" if failed == 0 else f"FAIL, {failed} mismatches")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
