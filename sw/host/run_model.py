"""Run the whole MiniLM sentence embedding with every matrix product on the KV260.

The NumPy golden model (model/golden) runs on the host and does what the PS does in the
MVP: tokenizer, embedding, quantization, softmax, LayerNorm, GELU, residual and pooling.
Every GEMM job (Q, K, V, score, context, attention dense, FFN1, FFN2 of the 12 layers) is
sent to the board over JTAG and its result is used by the next step, so the embedding is
computed by the PL. The weight COL packets are loaded into DDR once and reused.

    python sw/host/run_model.py [--text "..."] [--compare "..."] [--check] [--no-load]

--check also runs the pure NumPy model and requires the same embedding bit for bit.
--compare embeds a second sentence on the board and prints the cosine similarity.
"""

import argparse
import hashlib
import struct
import sys
import time
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from model.golden.config import DEFAULT_TEXT, HIDDEN_SIZE, MODEL_ID, MODEL_PATH  # noqa: E402
from model.golden.gemm_job import context_fields, linear_fields, score_fields  # noqa: E402
from model.golden.hwtypes import Fixed  # noqa: E402
from model.golden.layers import linear as linear_module  # noqa: E402
from model.golden.layers import self_attention as sa  # noqa: E402
from model.golden.model import SentenceEmbeddingModel  # noqa: E402
from model.golden.utils.fixed import FRAC_BITS, WIDE_BITS  # noqa: E402
from model.golden.utils.similarity import cosine_fixed  # noqa: E402
from sw.host.tpu_jtag import Board  # noqa: E402
from sw.host.tpu_stream import (  # noqa: E402
    PackedJob,
    SubJob,
    _col_packets,
    _row_packets,
    pack_job,
    tiles,
    unpack_job,
)

WEIGHT_HEADER_ADDR = 0x1F000000  # "WGT1", length, sha1 of the blob
WEIGHT_ADDR = 0x20000000
WEIGHT_MAGIC = 0x31544757
MAX_TOKENS = 128  # MT <= 8


class PL:
    """GEMM jobs on the board; weights resident in DDR."""

    def __init__(self, board, model):
        self.board = board
        self.weights = {}  # Linear.name -> (addr, length)
        self.jobs = 0
        self.cycles = 0
        self.job_time = 0.0
        self._load_weights(model)

    def _load_weights(self, model):
        linears = []

        def find(obj, depth=0):
            if isinstance(obj, linear_module.Linear):
                if all(obj is not seen for seen in linears):
                    linears.append(obj)
            elif depth < 4 and hasattr(obj, "__dict__"):
                for item in vars(obj).values():
                    find(item, depth + 1)

        for layer in model.layers:
            find(layer)
        blob, addr = bytearray(), WEIGHT_ADDR
        for lin in linears:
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
            packets = b"".join(_col_packets(sub, tiles(w.codes.shape[1])))
            self.weights[lin.name] = (addr, len(packets))
            pad = (-len(packets)) % 64
            blob += packets + bytes(pad)
            addr += len(packets) + pad
        digest = hashlib.sha1(blob).digest()
        header = self.board.read(WEIGHT_HEADER_ADDR, 28)
        magic, length = struct.unpack("<II", header[:8])
        if magic == WEIGHT_MAGIC and length == len(blob) and header[8:] == digest:
            print(f"weights already in DDR ({len(linears)} matrices, {len(blob) / 1e6:.1f} MB)")
            return
        print(f"loading {len(linears)} weight matrices ({len(blob) / 1e6:.1f} MB) into DDR ...")
        t0 = time.time()
        self.board.write(WEIGHT_ADDR, bytes(blob))
        self.board.write(WEIGHT_HEADER_ADDR, struct.pack("<II", WEIGHT_MAGIC, len(blob)) + digest)
        print(f"  done in {time.time() - t0:.1f} s")

    def _run(self, dim_k, mt, nt, batch, stream, out_len, w=(0, 0)):
        t0 = time.time()
        out, desc = self.board.run_one(dim_k, mt, nt, batch, stream, out_len, *w)
        self.job_time += time.time() - t0
        self.jobs += 1
        self.cycles += desc[11]
        return out

    def linear(self, lin, x):
        """Linear.forward_quantized on the PL: ROW packets from x, weights from DDR."""
        k = x.codes.shape[-1]
        n = lin.weight.codes.shape[1]
        a = x.codes.raw.reshape(-1, k)
        f = {
            name: np.asarray(v).reshape(-1)
            for name, v in linear_fields(x, lin.weight, lin.bias).items()
            if v is not None
        }
        sub = SubJob(a, lin.weight.codes.raw, f["m_row"], f["s_row"], f["m_col"], f["n_col"])
        mt, nt = tiles(a.shape[0]), tiles(n)
        stream = b"".join(_row_packets(sub, mt))
        job = PackedJob(k, mt, nt, 1, stream, [(a.shape[0], n)])
        out = self._run(k, mt, nt, 1, stream, job.out_len, self.weights[lin.name])
        c = unpack_job(job, out)[0]
        return Fixed(
            c.reshape(*x.codes.shape[:-1], n), WIDE_BITS, FRAC_BITS, name=f"{lin.name} output"
        )

    def batched(self, subjobs):
        job = pack_job(subjobs)
        out = self._run(job.dim_k, job.dim_mt, job.dim_nt, job.batch, job.stream, job.out_len)
        return np.stack(unpack_job(job, out))


def install(pl):
    """Route every matrix product of the model to the PL."""
    linear_module.Linear.forward_quantized = lambda self, x: pl.linear(self, x)

    def attention(self, hidden_states, attention_mask=None):
        batch_size, seq_len, _ = hidden_states.shape
        if batch_size != 1:
            raise ValueError("one sentence at a time")
        if attention_mask is None:
            attention_mask = np.ones((1, seq_len), dtype=np.int64)
        x = sa.quantize(hidden_states, axis=-1)
        q = self.split_heads(self.query.forward_quantized(x))
        k = self.split_heads(self.key.forward_quantized(x))
        v = self.split_heads(self.value.forward_quantized(x))
        q = sa.quantize(q, axis=-1)
        k = sa.quantize(k, axis=-1)
        v = sa.quantize(v, axis=-2)

        heads = q.codes.shape[1]

        def fields(f, h):
            return {
                name: (np.asarray(val)[0, h].reshape(-1) if val is not None else None)
                for name, val in f.items()
            }

        sf = score_fields(q.scale, k.scale)
        scores = pl.batched(
            [SubJob(q.codes.raw[0, h], k.codes.raw[0, h].T, **fields(sf, h)) for h in range(heads)]
        )
        scores = Fixed(scores[None], WIDE_BITS, FRAC_BITS, name="scores")

        mask = attention_mask[:, None, None, :] != 0
        probabilities, total = sa.softmax_fixed(scores, mask, self.exp2_lut)
        inverse_total = sa.reciprocal_fixed(sa.PROBABILITY_MAX * total, self.reciprocal_lut)

        cf = context_fields(inverse_total, v.scale)
        context = pl.batched(
            [
                SubJob(probabilities.raw[0, h], v.codes.raw[0, h], **fields(cf, h))
                for h in range(heads)
            ]
        )
        context = Fixed(context[None], WIDE_BITS, FRAC_BITS, name="context")
        context = context.transpose(0, 2, 1, 3).reshape(batch_size, seq_len, HIDDEN_SIZE)
        return context.resize(WIDE_BITS, name="context")

    sa.SelfAttention.__call__ = attention


def tokenize(tokenizer, text):
    return tokenizer(text, return_tensors="np", truncation=True, max_length=MAX_TOKENS)


def embed(model, inputs):
    return model(
        inputs["input_ids"],
        attention_mask=inputs["attention_mask"],
        token_type_ids=inputs.get("token_type_ids"),
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--text", default=DEFAULT_TEXT)
    parser.add_argument("--compare", help="second sentence: print the cosine similarity")
    parser.add_argument(
        "--check", action="store_true", help="also run the pure NumPy model and compare bit for bit"
    )
    parser.add_argument(
        "--no-load",
        action="store_true",
        help="board already loaded: skip reset, bitstream and runner",
    )
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args()

    from transformers import AutoTokenizer

    tokenizer = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    texts = [args.text] + ([args.compare] if args.compare else [])
    inputs = [tokenize(tokenizer, t) for t in texts]

    golden = []
    if args.check:  # before install() patches the model
        reference = SentenceEmbeddingModel(MODEL_PATH)
        golden = [embed(reference, i) for i in inputs]

    board = Board(verbose=args.verbose)
    try:
        if not args.no_load:
            print("loading the board over JTAG ...")
            board.load()
        mb = board.wait_ready()
        if mb["selftest"]:
            print(board.log())
            raise SystemExit("runner self-test failed")
        model = SentenceEmbeddingModel(MODEL_PATH)
        pl = PL(board, model)
        install(pl)

        embeddings = []
        for text, inp in zip(texts, inputs):
            pl.jobs, pl.cycles, pl.job_time = 0, 0, 0.0
            t0 = time.time()
            e = embed(model, inp)
            wall = time.time() - t0
            embeddings.append(e)
            values = e[0].astype(np.float64) / (1 << FRAC_BITS)
            print(f'\n"{text}"  ({inp["input_ids"].shape[1]} tokens)')
            print(
                f"  {pl.jobs} GEMM jobs on the PL: {pl.cycles} cycles = "
                f"{pl.cycles / 200e3:.2f} ms at 200 MHz"
            )
            print(f"  wall time {wall:.1f} s ({pl.job_time:.1f} s in JTAG round trips)")
            print(
                f"  embedding shape {e.shape}, Q.16; first 8: "
                + " ".join(f"{v:+.4f}" for v in values[:8])
            )
            print(f"  L2 norm {np.linalg.norm(values):.4f}")
    finally:
        board.close()

    ok = True
    if args.compare:
        score = int(cosine_fixed(embeddings[0], embeddings[1])[0])
        print(f"\ncosine similarity (PL embeddings, Q.15): {score / (1 << 15):.4f}")
    if args.check:
        for text, e, g in zip(texts, embeddings, golden):
            same = np.array_equal(e, g)
            ok &= same
            print(
                f'\nNumPy golden model: "{text[:40]}" '
                f"{'bit exact' if same else f'{np.count_nonzero(e != g)} values differ'}"
            )
        print("\nRESULT:", "PASS, embedding bit exact" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
