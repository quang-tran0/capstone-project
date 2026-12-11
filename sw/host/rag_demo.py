"""RAG search on the KV260: MiniLM embeddings computed entirely on the board.

The bare-metal runner (sw/src/main.c, minilm.c) runs every integer operator of the model on
the PS (A53, bare metal, caches on) and every matrix product as a GEMM job on the PL. The
host only tokenizes, sends token ids over JTAG and reads the results back.

  1. The model image (weights, embedding tables, LayerNorm constants, LUTs) is written to DDR
     once (skipped when the board already holds it).
  2. The chunks are embedded on the board and stored in a db in board memory.
  3. The query is embedded on the board and scored against the db (cosine on the PS).

    python sw/host/rag_demo.py [--query "..."] [--chunks 10] [--check] [--no-load]

--check recomputes every embedding and score with the NumPy golden model (bit exact).
"""

import argparse
import importlib.util
import json
import struct
import sys
import time
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from model.numpy.config import MODEL_ID, MODEL_PATH  # noqa: E402
from model.numpy.model import SentenceEmbeddingModel  # noqa: E402
from model.numpy.utils.similarity import cosine_fixed  # noqa: E402
from sw.host import model_image  # noqa: E402
from sw.host.tpu_jtag import Board  # noqa: E402

CMD_SYNC, CMD_EMBED = 1, 2
CMD_ADDR, RESULT_ADDR = 0x10900000, 0x10910000
MAX_TOKENS, HIDDEN, LAYERS, KINDS = 128, 384, 12, 6
TIMES = ["total", "embedding lookup", "LayerNorm", "quantize", "softmax + 1/E", "GELU",
         "residual add", "stream packing", "PL GEMM jobs", "cache maintenance",
         "result unpacking", "mean pooling", "cosine vs db"]
JOBS = ["QKV", "score", "context", "attn out", "FFN1", "FFN2"]
RESULT_HEAD = "<4I16Q12Q6Q6Q6Q"


def default_chunks():
    spec = importlib.util.spec_from_file_location("model_main", ROOT / "model/main.py")
    main = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(main)
    return list(main.DEFAULT_PASSAGES), main.DEFAULT_TEXT


def embed(board, tokens, store=0, compare=0):
    if len(tokens) > MAX_TOKENS:
        raise ValueError("at most 128 tokens")
    cmd = struct.pack(f"<4I{len(tokens)}I", len(tokens), store, compare, 0, *tokens)
    t0 = time.time()
    board.write(CMD_ADDR, cmd)
    mb = board.command(CMD_EMBED)
    head_len = struct.calcsize(RESULT_HEAD)
    raw = board.read(RESULT_ADDR, head_len + 4 * (HIDDEN + compare))
    host_s = time.time() - t0
    head = struct.unpack(RESULT_HEAD, raw[:head_len])
    status, n_tokens, jobs, hz = head[:4]
    if mb["failed"] or status:
        raise RuntimeError(f"embed failed: status {status}")
    values = np.frombuffer(raw[head_len:], dtype="<i4").astype(np.int64)
    return dict(tokens=n_tokens, jobs=jobs, hz=hz, ticks=head[4:20], layer=head[20:32],
                job_cycles=head[32:38], job_ticks=head[38:44], job_bytes=head[44:50],
                embedding=values[:HIDDEN], scores=values[HIDDEN:HIDDEN + compare],
                host_s=host_s)


def ms(ticks, hz):
    return 1e3 * ticks / hz


def report(r, title):
    hz, t = r["hz"], r["ticks"]
    total = t[0]
    print(f"\n==== {title}: {r['tokens']} tokens, {r['jobs']} GEMM jobs ====")
    print(f"on-board latency {ms(total, hz):8.2f} ms   (JTAG round trip seen by the host "
          f"{r['host_s']:.2f} s)")
    print(f"\n{'step':22} {'ms':>9} {'share':>7}")
    ps = 0
    for i in range(1, len(TIMES)):
        if t[i]:
            print(f"{TIMES[i]:22} {ms(t[i], hz):9.3f} {100 * t[i] / total:6.1f}%")
        if i not in (8,):
            ps += t[i]
    other = total - sum(t[1:len(TIMES)])
    print(f"{'other (loops, calls)':22} {ms(other, hz):9.3f} {100 * other / total:6.1f}%")
    print(f"{'-> PS work':22} {ms(ps + other, hz):9.3f} {100 * (ps + other) / total:6.1f}%")
    print(f"{'-> PL work':22} {ms(t[8], hz):9.3f} {100 * t[8] / total:6.1f}%")

    print(f"\n{'job':9} {'PL cycles':>10} {'@200MHz ms':>10} {'job ms':>8} {'MB in':>7} "
          f"{'MB/s':>7}")
    for k in range(KINDS):
        cyc, tk, by = r["job_cycles"][k], r["job_ticks"][k], r["job_bytes"][k]
        print(f"{JOBS[k]:9} {cyc:10} {cyc / 200e3:10.3f} {ms(tk, hz):8.3f} {by / 1e6:7.2f} "
              f"{by / max(ms(tk, hz), 1e-9) / 1e3:7.0f}")
    print("\nper layer (ms): " + " ".join(f"{ms(v, hz):.2f}" for v in r["layer"]))


def main():
    chunks, default_query = default_chunks()
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--query", default=default_query)
    parser.add_argument("--chunks", type=int, default=10, help="first N passages of model/main.py")
    parser.add_argument("--check", action="store_true", help="compare with the NumPy model")
    parser.add_argument("--no-load", action="store_true", help="runner already loaded")
    parser.add_argument("--json", help="write all measurements to this file")
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args()
    chunks = chunks[:args.chunks]

    from transformers import AutoTokenizer
    tokenizer = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    t0 = time.time()
    chunk_ids = [tokenizer(c, truncation=True, max_length=MAX_TOKENS)["input_ids"] for c in chunks]
    query_ids = tokenizer(args.query, truncation=True, max_length=MAX_TOKENS)["input_ids"]
    tokenize_ms = 1e3 * (time.time() - t0) / (len(chunks) + 1)

    model = SentenceEmbeddingModel(MODEL_PATH)
    img = model_image.build(model)

    board = Board(verbose=args.verbose)
    try:
        if not args.no_load:
            print("loading bitstream and runner over JTAG ...")
            board.load()
        mb = board.wait_ready()
        if mb["selftest"]:
            raise SystemExit("runner self-test failed:\n" + board.log())
        t0 = time.time()
        if model_image.upload(board, img):
            print(f"model image written: {img.size() / 1e6:.1f} MB in {time.time() - t0:.0f} s")
        else:
            print(f"model image already in DDR ({img.size() / 1e6:.1f} MB)")
        if board.command(CMD_SYNC)["done"] != 0:
            raise SystemExit("runner rejected the model description")

        print(f"\nembedding {len(chunks)} chunks on the board ...")
        chunk_res = []
        for i, ids in enumerate(chunk_ids):
            r = embed(board, ids, store=i + 1)
            chunk_res.append(r)
            print(f"  chunk {i:2}: {r['tokens']:3} tokens, {ms(r['ticks'][0], r['hz']):7.2f} ms "
                  f"on board  | {chunks[i][:60]}")
        query = embed(board, query_ids, compare=len(chunks))
    finally:
        board.close()

    scores = query["scores"] / 32768
    print(f"\nquery: \"{args.query}\"")
    print(f"{'rank':>4} {'#':>3} {'cosine':>8}  chunk")
    for rank, i in enumerate(np.argsort(-scores, kind="stable"), 1):
        print(f"{rank:4} {i:3} {scores[i]:8.4f}  {chunks[i][:80]}")

    report(query, "query")
    lat = [ms(r["ticks"][0], r["hz"]) for r in chunk_res]
    toks = [r["tokens"] for r in chunk_res]
    print(f"\nchunks: {min(toks)}..{max(toks)} tokens, on-board latency {min(lat):.1f}..{max(lat):.1f} "
          f"ms, mean {np.mean(lat):.1f} ms; host tokenizer {tokenize_ms:.2f} ms per text")

    ok = True
    if args.check:
        golden = [model(np.array([ids]))[0].astype(np.int64) for ids in chunk_ids + [query_ids]]
        for i, r in enumerate(chunk_res + [query]):
            if not np.array_equal(r["embedding"], golden[i]):
                ok = False
                print(f"embedding {i} differs from NumPy")
        ref_scores = [int(cosine_fixed(golden[-1], g)) for g in golden[:-1]]
        if list(query["scores"]) != ref_scores:
            ok = False
            print("cosine scores differ from NumPy")
        print("\nCHECK:", "PASS, every embedding and score bit exact with NumPy" if ok else "FAIL")

    if args.json:
        def clean(r):
            return {k: (v.tolist() if isinstance(v, np.ndarray) else list(v)
                        if isinstance(v, tuple) else v) for k, v in r.items()}
        Path(args.json).write_text(json.dumps(
            dict(query=args.query, chunks=chunks, query_result=clean(query),
                 chunk_results=[clean(r) for r in chunk_res]), ensure_ascii=False, indent=1))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
