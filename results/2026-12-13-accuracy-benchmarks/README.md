# Accuracy on public benchmarks, 2026-12-13

Accuracy of the integer arithmetic of the design on two public multilingual benchmarks, against
the float32 model and two INT8 libraries. Data-log entry D014 in
[`docs/research/data-log.md`](../../docs/research/data-log.md).

The board is bit-exact with the golden model (`model/golden/`) on every sentence tested on it
(D001–D003, D012), so the golden model run on the PC gives the embeddings the board would
produce. These sentences were **not** run on the board.

## Setup

- **Machine:** laptop, Intel Core i7-10750H (6 cores, 12 threads), Windows 11; 6 worker
  processes for the golden model. The scores do not depend on the load of the machine.
- **Source:** commit `06f2284` (branch `dev`) plus the new script `sw/host/accuracy.py`
  (md5 `b852f54aa8cd83b023ec6e973da00997`), committed together with this folder.
- **Software:** Python 3.12.10, NumPy 2.5.4, PyTorch 2.15.0+cpu, ONNX Runtime 1.32.0,
  transformers 5.22.0 (`model/.venv`).
- **Model:** `pretrained/paraphrase-multilingual-MiniLM-L12-v2/` (paths in
  `model/golden/config.py`); one sentence at a time, no padding, at most 128 tokens.
- **Engines:** `golden` (integer golden model = the board), `fp32` (PyTorch float32 of
  `model/float_ref/`), `torch_int8` (PyTorch dynamic INT8 quantization of every `Linear`),
  `ort_int8` (ONNX Runtime on the INT8 graph published with the model, mean pooling).
- **Data** (`benchmarks/`, not tracked; sources and revisions in `benchmarks/SOURCES.json`):
  - STS benchmark, machine-translated: Hugging Face `PhilipMay/stsb_multi_mt`, revision
    `3acaa3dd8c91649e0b8e627ffad891f059e47c8c`, test split, en/de/es/fr/zh, 1379 pairs each.
  - Tatoeba bitext mining: Hugging Face `mteb/tatoeba-bitext-mining`, revision
    `4f65d2990c55534b6aa84eeb7da78b1f13c97426`, test split, vie/deu/cmn with English, 1000
    pairs each.
  - 18,506 distinct sentences in total: 15.9 tokens on average, 105 at most, 7 of 64 tokens or
    more.
  - `benchmarks/` was filled by a one-off download script (parquet / jsonl.gz to TSV with
    columns as read by `accuracy.py`), run with `uv run --with pyarrow --with huggingface_hub`.

## Command

```bash
PYTHONUTF8=1 model/.venv/Scripts/python.exe -u sw/host/accuracy.py \
    results/2026-12-13-accuracy-benchmarks --workers 6 > results/2026-12-13-accuracy-benchmarks/run.log 2>&1
```

Run time: 1083 s for the float32 and INT8 engines, then about 75 minutes for the golden model.

## Files

| File | Content |
| --- | --- |
| `run.log` | Progress and every metric as printed |
| `metrics.json`, `metrics.csv` | One row per dataset and engine: Spearman/Pearson (STS), Recall@1/5/10 and MRR in both directions (Tatoeba); cosine with fp32 per engine (min, mean, 1st percentile, count below 0.998); dataset sources |
| `sts_pairs.csv` | Cosine of every STS pair for every engine, with the gold score |
| `tatoeba_ranks.csv` | Rank of the translation of every Tatoeba sentence, per engine and direction |

`sw/host/plot_results.py` turns `metrics.json` into `docs/report/tables/accuracy-bench.tex`.

## Main numbers

| | fp32 | golden (board) | ORT INT8 | PyTorch INT8 |
| --- | --- | --- | --- | --- |
| STS Spearman ×100, range over 5 languages | 78.87–84.42 | 0.04–0.12 below fp32 | 0.24–0.59 below | 0.14–1.06 below |
| Tatoeba Recall@1, mean of both directions (vie/deu/cmn) | 96.70 / 98.05 / 96.25 | 96.70 / 98.15 / 96.20 | 96.90 / 97.85 / 96.35 | 96.50 / 97.85 / 95.65 |
| Cosine with fp32, mean / min | 1 | 0.99940 / 0.99354 | 0.99620 / 0.92720 | 0.97244 / 0.64804 |
| Sentences below cosine 0.998 | 0 | 51 (0.3 %) | 14,512 (78.4 %) | 18,506 (100 %) |

## Notes

- A first run of the same command on 2026-12-13 was lost when the laptop shut down during the
  golden phase; this folder is the complete rerun (started 19:03, finished 20:36).
- The benchmark sentences are short: they do not test the long chunks (80–127 tokens) where the
  board run of D002/D012 showed cosines below 0.998.
- Tatoeba differences between engines are one to a few searches out of 2000, too small to rank
  them.
