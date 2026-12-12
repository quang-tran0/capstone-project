"""Run every GEMM job of one MiniLM sentence on the KV260 and check it bit for bit.

The NumPy golden model (model/golden) runs on the host. Every matrix product it computes
(Q, K, V, attention dense, FFN1, FFN2 per layer; the 12 score and 12 context heads as one
batched job each) is captured with its fields, packed in the PL stream format, run on the
board through the bare-metal runner over JTAG, and compared with gemm_job.

    python sw/host/check_model.py [--text "..."] [--layers 12] [--no-load] [--dry-run]

--dry-run packs and checks the jobs against the host model of the stream only, no board.
"""

import argparse
import sys
import time
from collections import defaultdict
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from model.golden.config import DEFAULT_TEXT, MODEL_ID, MODEL_PATH, NUM_HEADS  # noqa: E402
from model.golden.gemm_job import context_fields, gemm_job, linear_fields, score_fields  # noqa: E402
from model.golden.layers import linear as linear_module  # noqa: E402
from model.golden.layers import self_attention as attention_module  # noqa: E402
from model.golden.model import SentenceEmbeddingModel  # noqa: E402
from sw.host.tpu_stream import SubJob, pack_job, unpack_job  # noqa: E402

LINEAR_KINDS = {
    "attention.self.query": "query",
    "attention.self.key": "key",
    "attention.self.value": "value",
    "attention.output.dense": "attn_out",
    "intermediate.dense": "ffn1",
    "output.dense": "ffn2",
}


def _flat(fields):
    return {n: (np.asarray(v).reshape(-1) if v is not None else None) for n, v in fields.items()}


def capture_jobs(text, layers):
    """Runs the model once; returns [(name, [SubJob]), ...] in execution order."""
    jobs = []
    original_forward = linear_module.Linear.forward_quantized

    def forward(self, x):
        output = original_forward(self, x)
        layer = int(self.name.split(".", 1)[0])
        if layer < layers:
            k = x.codes.shape[-1]
            f = _flat(linear_fields(x, self.weight, self.bias))
            jobs.append(
                (
                    f"L{layer}.{LINEAR_KINDS[self.name.split('.', 1)[1]]}",
                    [SubJob(x.codes.raw.reshape(-1, k), self.weight.codes.raw, **f)],
                )
            )
        return output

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

    original_call = attention_module.SelfAttention.__call__

    def call(self, hidden_states, attention_mask=None):
        capture.clear()
        context = original_call(self, hidden_states, attention_mask)
        layer = len([n for n, _ in jobs if n.endswith(".score")])
        if layer >= layers:
            return context
        _, q, k, v = capture["quantized"]
        sf, cf = score_fields(q.scale, k.scale), context_fields(capture["inverse_total"], v.scale)
        scores, contexts = [], []
        for h in range(NUM_HEADS):
            f = {
                n: (np.asarray(val)[0, h].reshape(-1) if val is not None else None)
                for n, val in sf.items()
            }
            scores.append(SubJob(q.codes.raw[0, h], k.codes.raw[0, h].T, **f))
            f = {
                n: (np.asarray(val)[0, h].reshape(-1) if val is not None else None)
                for n, val in cf.items()
            }
            contexts.append(SubJob(capture["probabilities"].raw[0, h], v.codes.raw[0, h], **f))
        jobs.append((f"L{layer}.score", scores))
        jobs.append((f"L{layer}.context", contexts))
        return context

    linear_module.Linear.forward_quantized = forward
    attention_module.quantize = quantize
    attention_module.softmax_fixed = softmax_fixed
    attention_module.reciprocal_fixed = reciprocal_fixed
    attention_module.SelfAttention.__call__ = call
    try:
        from transformers import AutoTokenizer

        tokenizer = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
        inputs = tokenizer(text, return_tensors="np")
        model = SentenceEmbeddingModel(MODEL_PATH)
        model(
            inputs["input_ids"],
            attention_mask=inputs["attention_mask"],
            token_type_ids=inputs.get("token_type_ids"),
        )
    finally:
        linear_module.Linear.forward_quantized = original_forward
        attention_module.quantize = original_quantize
        attention_module.softmax_fixed = original_softmax
        attention_module.reciprocal_fixed = original_reciprocal
        attention_module.SelfAttention.__call__ = original_call
    return jobs, int(inputs["input_ids"].shape[1])


def expected(subjobs):
    out = []
    for s in subjobs:
        c, overflow = gemm_job(s.a, s.b, s.m_row, s.s_row, s.m_col, s.n_col, s.bias)
        if overflow.any():
            raise OverflowError("job overflows 32 bits")
        out.append(c)
    return out


def host_result(packed, subjobs):
    """What the PL should return, rebuilt as an output stream (checks pack/unpack only)."""
    mt, nt = packed.dim_mt, packed.dim_nt
    v = np.zeros((packed.batch, nt, mt, 16, 16), dtype=np.int64)
    for i, c in enumerate(expected(subjobs)):
        p = np.zeros((mt * 16, nt * 16), dtype=np.int64)
        p[: c.shape[0], : c.shape[1]] = c
        v[i] = p.reshape(mt, 16, nt, 16).transpose(2, 0, 1, 3)
    return (v & 0xFFFFFFFF).astype("<u4").tobytes()


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--text", default=DEFAULT_TEXT)
    parser.add_argument("--layers", type=int, default=12, help="encoder layers to run (1..12)")
    parser.add_argument(
        "--no-load",
        action="store_true",
        help="board already loaded: skip reset, bitstream and runner",
    )
    parser.add_argument("--dry-run", action="store_true", help="no board, check packing only")
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args()

    t0 = time.time()
    jobs, tokens = capture_jobs(args.text, args.layers)
    packed = [pack_job(subs) for _, subs in jobs]
    print(
        f"{tokens} tokens, {len(jobs)} jobs, {sum(len(p.stream) for p in packed) / 1e6:.2f} MB "
        f"of input streams (model run {time.time() - t0:.1f} s)"
    )

    if args.dry_run:
        outputs = [host_result(p, subs) for p, (_, subs) in zip(packed, jobs)]
        results, mb = [(0,) * 16] * len(jobs), {}
    else:
        from sw.host.tpu_jtag import JOB_ERRORS, Board

        board = Board(verbose=args.verbose)
        try:
            if not args.no_load:
                print("loading the board over JTAG ...")
                board.load()
            mb = board.wait_ready()
            print("---- runner log ----\n" + board.log().rstrip() + "\n--------------------")
            if mb["selftest"]:
                print(f"runner self-test failed ({mb['selftest']} jobs)")
            outputs, results, mb = board.run_jobs(packed)
        finally:
            board.close()
        print(
            f"upload {mb['upload_bytes'] / 1e6:.2f} MB in {mb['upload_s']:.1f} s, "
            f"download {mb['download_bytes'] / 1e6:.2f} MB in {mb['download_s']:.1f} s"
        )
        if mb["failed"]:
            i = mb["failed"] - 1
            r = results[i]
            print(f"job {i} ({jobs[i][0]}) failed: {JOB_ERRORS[r[12]]}, STATUS 0x{r[10]:x}")

    stats = defaultdict(lambda: [0, 0, 0, 0])  # jobs, elements, mismatches, cycles
    failed = 0
    for (name, subs), p, out, r in zip(jobs, packed, outputs, results):
        kind = name.split(".", 1)[1]
        got = unpack_job(p, out)
        bad = sum(int(np.count_nonzero(g != e)) for g, e in zip(got, expected(subs)))
        s = stats[kind]
        s[0] += 1
        s[1] += sum(g.size for g in got)
        s[2] += bad
        s[3] += r[11]
        if bad and failed < 5:
            print(f"  {name}: {bad} mismatches")
        failed += bad

    print(f"\n{'job':10} {'jobs':>5} {'elements':>10} {'mismatch':>9} {'PL cycles':>11}")
    for kind, (n, el, bad, cyc) in stats.items():
        print(f"{kind:10} {n:5} {el:10} {bad:9} {cyc:11}")
    if not args.dry_run:
        cycles = mb["cycles_lo"] | mb["cycles_hi"] << 32
        ticks = mb["ticks_lo"] | mb["ticks_hi"] << 32
        print(
            f"\nPL: {cycles} cycles = {cycles / 200e3:.2f} ms at 200 MHz; "
            f"runner wall time {ticks / max(mb['timer_freq'], 1) * 1e3:.2f} ms"
        )
    ok = failed == 0 and (args.dry_run or mb["done"] == len(jobs))
    print("\nRESULT:", "PASS, bit exact" if ok else f"FAIL, {failed} mismatches")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
