"""Accuracy of the board's arithmetic on public benchmarks, against float32 and INT8 references.

    python sw/host/accuracy.py <output folder> [--workers 4] [--limit N]

The board is bit-exact with the golden model (model/golden/) on every sentence tested, so the
golden model run on the PC gives the board's embeddings. Engines, one sentence at a time (no
padding), at most 128 tokens:

  golden      integer golden model = the board
  fp32        PyTorch float32 model of model/float_ref/ (same weights as the ONNX graph)
  torch_int8  PyTorch dynamic INT8 quantization of every Linear of fp32
  ort_int8    ONNX Runtime on the INT8 graph published with the model (model_quint8_avx2.onnx)

Datasets (benchmarks/, downloaded once from Hugging Face, see benchmarks/SOURCES.json):

  stsb_multi_mt-<lang>-test.tsv   STS benchmark test set, 1379 pairs, gold score 0..5:
                                  Spearman and Pearson correlation of the cosine with the score
  tatoeba-<xxx>-eng-test.tsv      Tatoeba bitext mining, 1000 translation pairs: for each
                                  sentence, rank of its translation among the 1000 by cosine;
                                  Recall@1/5/10 and MRR, both directions

Writes metrics.json and metrics.csv (one row per dataset and engine), sts_pairs.csv (cosine of
every pair for every engine) and tatoeba_ranks.csv (rank of every translation), so every
metric can be recomputed without the models.
"""

import csv
import json
import os
import sys
import time
from multiprocessing import Pool
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
BENCH = ROOT / "benchmarks"
MAX_TOKENS = 128

_golden = None
_tok = None


def tokenizer():
    from transformers import AutoTokenizer

    from model.golden.config import MODEL_ID

    return AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)


def ids_of(tok, text):
    return tok(text, truncation=True, max_length=MAX_TOKENS)["input_ids"]


def _golden_init():
    global _golden, _tok
    from model.golden.config import MODEL_PATH
    from model.golden.model import SentenceEmbeddingModel

    _golden = SentenceEmbeddingModel(MODEL_PATH)
    _tok = tokenizer()


def _golden_embed(text):
    ids = ids_of(_tok, text)
    return text, _golden(np.array([ids]))[0].astype(np.float64)


def read_tsv(path):
    with open(path, encoding="utf-8") as f:
        return list(csv.DictReader(f, delimiter="\t", quoting=csv.QUOTE_NONE))


def spearman(x, y):
    def rank(v):
        v = np.asarray(v, np.float64)
        order = np.argsort(v, kind="mergesort")
        r = np.empty(len(v))
        r[order] = np.arange(len(v), dtype=np.float64)
        for val in np.unique(v):  # average rank for ties
            idx = v == val
            if idx.sum() > 1:
                r[idx] = r[idx].mean()
        return r

    return float(np.corrcoef(rank(x), rank(y))[0, 1])


def unit(e):
    e = np.asarray(e, np.float64)
    return e / np.linalg.norm(e, axis=-1, keepdims=True)


def main():
    import argparse

    import onnxruntime as ort
    import torch

    from model.golden.config import MODEL_INT8_PATH, MODEL_PATH

    p = argparse.ArgumentParser()
    p.add_argument("out")
    p.add_argument("--workers", type=int, default=4)
    p.add_argument("--limit", type=int, default=0, help="first N rows of each set (smoke test)")
    a = p.parse_args()
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)

    sets = {}
    for f in sorted(BENCH.glob("*.tsv")):
        rows = read_tsv(f)
        sets[f.stem] = rows[: a.limit] if a.limit else rows
    texts = sorted(
        {r[k] for rows in sets.values() for r in rows for k in ("sentence1", "sentence2")}
    )
    print(f"{len(sets)} sets, {len(texts)} distinct sentences")

    tok = tokenizer()
    lengths = {t: len(ids_of(tok, t)) for t in texts}
    sys.path.insert(0, str(ROOT / "model/float_ref"))
    from model.float_ref.main import SentenceEmbeddingModel as TorchModel
    from model.float_ref.main import load_model_from_onnx

    torch.set_num_threads(2)
    fp32 = TorchModel(load_model_from_onnx(MODEL_PATH)).eval()
    int8 = torch.ao.quantization.quantize_dynamic(fp32, {torch.nn.Linear}, dtype=torch.qint8)
    so = ort.SessionOptions()
    so.intra_op_num_threads = 2
    sess = ort.InferenceSession(str(MODEL_INT8_PATH), so, providers=["CPUExecutionProvider"])

    emb = {e: {} for e in ("golden", "fp32", "torch_int8", "ort_int8")}
    t0 = time.time()
    with torch.inference_mode():
        for t in texts:
            ids = ids_of(tok, t)
            x = torch.tensor([ids])
            mask = torch.ones_like(x)
            emb["fp32"][t] = fp32(x, attention_mask=mask)[0].numpy().astype(np.float64)
            emb["torch_int8"][t] = int8(x, attention_mask=mask)[0].numpy().astype(np.float64)
            arr = np.array([ids], np.int64)
            feeds = {
                "input_ids": arr,
                "attention_mask": np.ones_like(arr),
                "token_type_ids": np.zeros_like(arr),
            }
            emb["ort_int8"][t] = sess.run(None, feeds)[0][0].mean(axis=0).astype(np.float64)
    print(f"float and INT8 references: {time.time() - t0:.0f} s")

    t0 = time.time()
    with Pool(a.workers, initializer=_golden_init) as pool:
        for i, (t, e) in enumerate(pool.imap_unordered(_golden_embed, texts, chunksize=8)):
            emb["golden"][t] = e
            if i % 500 == 499:
                el = time.time() - t0
                print(
                    f"  golden {i + 1}/{len(texts)}  {el:.0f} s, "
                    f"eta {el / (i + 1) * (len(texts) - i - 1):.0f} s"
                )
    print(f"golden model: {time.time() - t0:.0f} s")

    engines = list(emb)
    metrics, sts_rows, rank_rows = [], [], []
    for name, rows in sets.items():
        if name.startswith("stsb"):
            gold = [float(r["score"]) for r in rows]
            cos = {}
            for e in engines:
                u1 = unit([emb[e][r["sentence1"]] for r in rows])
                u2 = unit([emb[e][r["sentence2"]] for r in rows])
                cos[e] = (u1 * u2).sum(axis=1)
                metrics.append(
                    dict(
                        dataset=name,
                        engine=e,
                        pairs=len(rows),
                        spearman=spearman(cos[e], gold),
                        pearson=float(np.corrcoef(cos[e], gold)[0, 1]),
                    )
                )
            for i in range(len(rows)):
                sts_rows.append(
                    dict(
                        dataset=name,
                        pair=i,
                        score=gold[i],
                        **{f"cos_{e}": cos[e][i] for e in engines},
                    )
                )
        else:
            for e in engines:
                src = unit([emb[e][r["sentence1"]] for r in rows])
                tgt = unit([emb[e][r["sentence2"]] for r in rows])
                sim = src @ tgt.T
                row = dict(dataset=name, engine=e, pairs=len(rows))
                for d, s in (("x2eng", sim), ("eng2x", sim.T)):
                    # rank of the true translation (1 = best); ties counted against the true one
                    ranks = 1 + (s > np.diag(s)[:, None]).sum(axis=1)
                    row.update(
                        {
                            f"{d}_r1": float((ranks <= 1).mean()),
                            f"{d}_r5": float((ranks <= 5).mean()),
                            f"{d}_r10": float((ranks <= 10).mean()),
                            f"{d}_mrr": float((1 / ranks).mean()),
                        }
                    )
                    rank_rows += [
                        dict(dataset=name, engine=e, direction=d, pair=i, rank=int(k))
                        for i, k in enumerate(ranks)
                    ]
                metrics.append(row)

    # agreement of each engine with fp32, per sentence
    agree = {}
    for e in engines:
        c = [float(unit(emb[e][t]) @ unit(emb["fp32"][t])) for t in texts]
        agree[e] = dict(
            min=min(c),
            mean=float(np.mean(c)),
            p01=float(np.percentile(c, 1)),
            below_0998=int(sum(x < 0.998 for x in c)),
        )
    long_texts = [t for t in texts if lengths[t] >= 64]

    def write(path, data):
        keys = list(dict.fromkeys(k for r in data for k in r))
        with open(path, "w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, keys, restval="")
            w.writeheader()
            w.writerows(data)

    write(out / "metrics.csv", metrics)
    write(out / "sts_pairs.csv", sts_rows)
    write(out / "tatoeba_ranks.csv", rank_rows)
    (out / "metrics.json").write_text(
        json.dumps(
            dict(
                date=time.strftime("%Y-%m-%d %H:%M %z"),
                sentences=len(texts),
                tokens_max=max(lengths.values()),
                tokens_mean=float(np.mean(list(lengths.values()))),
                sentences_64_tokens_or_more=len(long_texts),
                cosine_with_fp32=agree,
                metrics=metrics,
                sources=json.loads((BENCH / "SOURCES.json").read_text(encoding="utf-8")),
                cpu_count=os.cpu_count(),
                note=__doc__,
            ),
            indent=1,
        ),
        encoding="utf-8",
    )
    for m in metrics:
        print({k: round(v, 4) if isinstance(v, float) else v for k, v in m.items()})
    print("cosine with fp32:", json.dumps(agree, indent=1))


if __name__ == "__main__":
    main()
