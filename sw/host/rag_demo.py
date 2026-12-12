"""RAG search on the KV260: MiniLM embeddings computed entirely on the board.

The bare-metal runner (sw/src/main.c, minilm.c) runs every integer operator of the model on
the PS (A53, bare metal, caches on) and every matrix product as a GEMM job on the PL. The
host only tokenizes, sends token ids over JTAG and reads the results back.

  1. The model image (weights, embedding tables, LayerNorm constants, LUTs) is written to DDR
     once (skipped when the board already holds it).
  2. The chunks are embedded on the board and stored in a db in board memory.
  3. The query is embedded on the board and scored against the db (cosine on the PS).

    python sw/host/rag_demo.py [--query "..."]... [--chunks 10 | --doc FILE] [--check] [--torch]
                               [--no-load] [--json FILE]

--check recomputes every embedding and score with the NumPy golden model (bit exact);
--torch compares the embeddings and the rankings with PyTorch float32.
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

from model.golden.config import MODEL_ID, MODEL_PATH  # noqa: E402
from model.golden.model import SentenceEmbeddingModel  # noqa: E402
from model.golden.utils.similarity import cosine_fixed  # noqa: E402
from sw.host import model_image  # noqa: E402
from sw.host.tpu_jtag import Board  # noqa: E402

CMD_SYNC, CMD_EMBED = 1, 2
CMD_ADDR, RESULT_ADDR = 0x10900000, 0x10910000
MAX_TOKENS, HIDDEN, LAYERS, KINDS = 128, 384, 12, 6
TIMES = [
    "total",
    "embedding lookup",
    "LayerNorm",
    "quantize",
    "softmax + 1/E",
    "GELU",
    "residual add",
    "stream packing",
    "PL GEMM jobs",
    "cache maintenance",
    "result unpacking",
    "mean pooling",
    "cosine vs db",
]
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
    return dict(
        tokens=n_tokens,
        jobs=jobs,
        hz=hz,
        ticks=head[4:20],
        layer=head[20:32],
        job_cycles=head[32:38],
        job_ticks=head[38:44],
        job_bytes=head[44:50],
        embedding=values[:HIDDEN],
        scores=values[HIDDEN : HIDDEN + compare],
        host_s=host_s,
    )


def ms(ticks, hz):
    return 1e3 * ticks / hz


def report(r, title):
    hz, t = r["hz"], r["ticks"]
    total = t[0]
    print(f"\n==== {title}: {r['tokens']} tokens, {r['jobs']} GEMM jobs ====")
    print(
        f"on-board latency {ms(total, hz):8.2f} ms   (JTAG round trip seen by the host "
        f"{r['host_s']:.2f} s)"
    )
    print(f"\n{'step':22} {'ms':>9} {'share':>7}")
    ps = 0
    for i in range(1, len(TIMES)):
        if t[i]:
            print(f"{TIMES[i]:22} {ms(t[i], hz):9.3f} {100 * t[i] / total:6.1f}%")
        if i not in (8,):
            ps += t[i]
    other = total - sum(t[1 : len(TIMES)])
    print(f"{'other (loops, calls)':22} {ms(other, hz):9.3f} {100 * other / total:6.1f}%")
    print(f"{'-> PS work':22} {ms(ps + other, hz):9.3f} {100 * (ps + other) / total:6.1f}%")
    print(f"{'-> PL work':22} {ms(t[8], hz):9.3f} {100 * t[8] / total:6.1f}%")

    print(
        f"\n{'job':9} {'PL cycles':>10} {'@200MHz ms':>10} {'job ms':>8} {'MB in':>7} {'MB/s':>7}"
    )
    for k in range(KINDS):
        cyc, tk, by = r["job_cycles"][k], r["job_ticks"][k], r["job_bytes"][k]
        print(
            f"{JOBS[k]:9} {cyc:10} {cyc / 200e3:10.3f} {ms(tk, hz):8.3f} {by / 1e6:7.2f} "
            f"{by / max(ms(tk, hz), 1e-9) / 1e3:7.0f}"
        )
    print("\nper layer (ms): " + " ".join(f"{ms(v, hz):.2f}" for v in r["layer"]))


def torch_embeddings(texts_ids):
    """PyTorch float32 embeddings (model/float_ref) of every token-id list."""
    import torch

    sys.path.insert(0, str(ROOT / "model/float_ref"))
    from main import SentenceEmbeddingModel as TorchModel
    from main import load_model_from_onnx

    fp32 = TorchModel(load_model_from_onnx(MODEL_PATH)).eval()
    out = []
    with torch.inference_mode():
        for ids in texts_ids:
            x = torch.tensor([ids])
            out.append(fp32(x, attention_mask=torch.ones_like(x))[0].numpy().astype(np.float64))
    return out


def cos(a, b):
    a, b = np.asarray(a, np.float64), np.asarray(b, np.float64)
    return float(a @ b / np.linalg.norm(a) / np.linalg.norm(b))


def main():
    chunks, default_query = default_chunks()
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--query",
        action="append",
        help="query (repeat for several); default: the default text of model/main.py",
    )
    parser.add_argument("--chunks", type=int, default=10, help="first N passages of model/main.py")
    parser.add_argument("--doc", help="take the chunks from this document (sw/host/chunker.py)")
    parser.add_argument("--check", action="store_true", help="compare with the NumPy model")
    parser.add_argument(
        "--torch", action="store_true", help="also compare with PyTorch float32 (cosine, ranking)"
    )
    parser.add_argument("--no-load", action="store_true", help="runner already loaded")
    parser.add_argument("--json", help="write all measurements to this file")
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args()
    queries = args.query or [default_query]

    from transformers import AutoTokenizer

    tokenizer = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    if args.doc:
        from sw.host.chunker import chunk_file

        chunks = [c.text for c in chunk_file(args.doc, tokenizer)]
    else:
        chunks = chunks[: args.chunks]
    t0 = time.time()
    chunk_ids = [tokenizer(c, truncation=True, max_length=MAX_TOKENS)["input_ids"] for c in chunks]
    query_ids = [tokenizer(q, truncation=True, max_length=MAX_TOKENS)["input_ids"] for q in queries]
    tokenize_ms = 1e3 * (time.time() - t0) / (len(chunks) + len(queries))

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
        if model_image.ensure(board, img) != 0:
            raise SystemExit("runner rejected the model description")

        print(f"\nembedding {len(chunks)} chunks on the board ...")
        chunk_res = []
        for i, ids in enumerate(chunk_ids):
            r = embed(board, ids, store=i + 1)
            chunk_res.append(r)
            print(
                f"  chunk {i:2}: {r['tokens']:3} tokens, {ms(r['ticks'][0], r['hz']):7.2f} ms "
                f"on board  | {chunks[i][:60]!r}"
            )
        query_res = [embed(board, ids, compare=len(chunks)) for ids in query_ids]
    finally:
        board.close()

    for q, query in zip(queries, query_res):
        scores = query["scores"] / 32768
        print(f'\nquery: "{q}"')
        print(f"{'rank':>4} {'#':>3} {'cosine':>8}  chunk")
        for rank, i in enumerate(np.argsort(-scores, kind="stable")[:5], 1):
            print(f"{rank:4} {i:3} {scores[i]:8.4f}  {chunks[i][:80]!r}")
        report(query, "query")
    lat = [ms(r["ticks"][0], r["hz"]) for r in chunk_res]
    toks = [r["tokens"] for r in chunk_res]
    print(
        f"\nchunks: {min(toks)}..{max(toks)} tokens, on-board latency "
        f"{min(lat):.1f}..{max(lat):.1f} "
        f"ms, mean {np.mean(lat):.1f} ms, total {sum(lat) / 1e3:.2f} s; "
        f"host tokenizer {tokenize_ms:.2f} ms per text"
    )

    ok, check, accuracy = True, None, None
    all_res, all_ids = chunk_res + query_res, chunk_ids + query_ids
    if args.check:
        golden = [model(np.array([ids]))[0].astype(np.int64) for ids in all_ids]
        bad = [i for i, r in enumerate(all_res) if not np.array_equal(r["embedding"], golden[i])]
        for qi, query in enumerate(query_res):
            g = golden[len(chunks) + qi]
            if list(query["scores"]) != [int(cosine_fixed(g, c)) for c in golden[: len(chunks)]]:
                bad.append(f"scores of query {qi}")
        ok = not bad
        check = dict(embeddings=len(all_res), bit_exact=ok, mismatches=[str(b) for b in bad])
        print(
            "\nCHECK:",
            f"PASS, all {len(all_res)} embeddings and every score bit exact with NumPy"
            if ok
            else f"FAIL {bad}",
        )
    if args.torch:
        ref = torch_embeddings(all_ids)
        c = np.array([cos(r["embedding"], f) for r, f in zip(all_res, ref)])
        ranks = []
        for qi in range(len(queries)):
            board_order = np.argsort(-query_res[qi]["scores"], kind="stable")
            fq = ref[len(chunks) + qi]
            float_scores = np.array([cos(fq, ref[i]) for i in range(len(chunks))])
            float_order = np.argsort(-float_scores, kind="stable")
            same = 0
            while same < len(chunks) and board_order[same] == float_order[same]:
                same += 1
            ranks.append(
                dict(
                    top1_same=bool(board_order[0] == float_order[0]),
                    leading_ranks_identical=same,
                    max_score_error=float(
                        np.max(np.abs(query_res[qi]["scores"] / 32768 - float_scores))
                    ),
                )
            )
        accuracy = dict(
            sentences=len(c),
            cos_min=float(c.min()),
            cos_mean=float(c.mean()),
            below_0998=int((c < 0.998).sum()),
            cos_per_text=c.tolist(),
            tokens_per_text=[r["tokens"] for r in all_res],
            queries=ranks,
        )
        print(
            f"\nvs PyTorch float32 on {len(c)} sentences: cosine min {c.min():.5f}, "
            f"mean {c.mean():.5f}, {int((c < 0.998).sum())} below 0.998; rankings {ranks}"
        )

    if args.json:

        def clean(r):
            return {
                k: (
                    v.tolist()
                    if isinstance(v, np.ndarray)
                    else list(v)
                    if isinstance(v, tuple)
                    else v
                )
                for k, v in r.items()
            }

        Path(args.json).write_text(
            json.dumps(
                dict(
                    date=time.strftime("%Y-%m-%d %H:%M"),
                    document=args.doc,
                    queries=queries,
                    chunks=chunks,
                    query_results=[clean(q) for q in query_res],
                    chunk_results=[clean(r) for r in chunk_res],
                    check=check,
                    accuracy=accuracy,
                    host_tokenizer_ms=tokenize_ms,
                ),
                ensure_ascii=False,
                indent=1,
            )
        )
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
