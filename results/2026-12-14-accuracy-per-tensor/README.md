# Ablation: per-tensor scales on the public benchmarks, 2026-12-14

The benchmarks of D014 ([`../2026-12-13-accuracy-benchmarks/`](../2026-12-13-accuracy-benchmarks/))
rerun with a variant of the golden model that has **one scale per tensor** instead of the
design's per-token and per-channel scales. It measures how much of the accuracy of the design
comes from the granularity of its scales. Data-log entry D015 in
[`docs/research/data-log.md`](../../docs/research/data-log.md).

This is a software experiment on the PC. The variant is not the board's arithmetic and was not
run on the board.

## Setup

- **Machine:** laptop, Intel Core i7-10750H (6 cores, 12 threads), Windows 11; 6 worker
  processes for the golden model. Other work (report builds, commits) ran during the run; the
  scores do not depend on the load of the machine.
- **Source:** commit `06f2284` (branch `dev`) when the run started; `model/golden/` unchanged
  since `0f854b1`. Script `sw/host/accuracy_per_tensor.py` (md5
  `679431c2fc29249fca63e0401729ed9f`), committed together with this folder, which runs
  `sw/host/accuracy.py` unchanged (md5 `b852f54aa8cd83b023ec6e973da00997`, as in D014).
- **Software, model and data:** as in D014 (Python 3.12.10, PyTorch 2.15.0+cpu, ONNX Runtime
  1.32.0, transformers 5.22.0 in `model/.venv`; same `benchmarks/` files, 18,506 distinct
  sentences).
- **Variant** (engine `golden` in the output): in every golden-model worker, the script replaces
  - the per-token quantizer of activations, $Q$, $K$ and the per-channel quantizer of $V$ by one
    with a single scale for the whole tensor of the sentence;
  - the per-output-channel quantizer of the `Linear` weights by one with a single scale per
    matrix.

  The embedding tables keep one scale per row; softmax, LayerNorm, GELU and rescale are the
  golden model unchanged. `model/golden/` is not modified.
- The engines `fp32`, `torch_int8` and `ort_int8` are recomputed as in D014; their results are
  identical to D014.

## Command

```bash
PYTHONUTF8=1 model/.venv/Scripts/python.exe -u sw/host/accuracy_per_tensor.py \
    results/2026-12-14-accuracy-per-tensor --workers 6 > results/2026-12-14-accuracy-per-tensor/run.log 2>&1
```

Run time: 1415 s for the float32 and INT8 engines, then 6014 s for the golden model (finished
13:34 +0700).

## Files

Same layout as D014: `run.log`, `metrics.json`, `metrics.csv`, `sts_pairs.csv`,
`tatoeba_ranks.csv`. In all of them, `golden` is the per-tensor variant.

## Main numbers

Design = per-token/per-channel golden model of D014.

| | fp32 | design (D014) | per-tensor variant | ORT INT8 | PyTorch INT8 |
| --- | --- | --- | --- | --- | --- |
| STS Spearman ×100 vs fp32 (en / de / es / fr / zh) | 84.42 / 78.87 / 81.10 / 79.90 / 80.47 | 0.04–0.12 below | +0.16 / −0.47 / −0.54 / −0.73 / −0.11 | 0.24–0.59 below | 0.14–1.06 below |
| Tatoeba Recall@1, mean of both directions (vie / deu / cmn) | 96.70 / 98.05 / 96.25 | 96.70 / 98.15 / 96.20 | 96.85 / 97.80 / 95.55 | 96.90 / 97.85 / 96.35 | 96.50 / 97.85 / 95.65 |
| Cosine with fp32, mean / min | 1 | 0.99940 / 0.99354 | 0.97450 / 0.70921 | 0.99620 / 0.92720 | 0.97244 / 0.64804 |
| Sentences below cosine 0.998 | 0 | 51 (0.3 %) | 18,506 (100 %) | 14,512 (78.4 %) | 18,506 (100 %) |

## Notes

- With one scale per tensor, the golden model falls to about the level of PyTorch dynamic INT8
  and below ONNX Runtime INT8. ONNX Runtime's graph (`model_quint8_avx2.onnx`) uses unsigned
  8-bit activations with a zero point, a scheme not examined here, so its better score is not
  explained by this ablation.
- Only the granularity of the scales was changed. The earlier figure of "about 0.85" in older
  documents (`docs/guide/06 - Quantization.md`) comes from a different experiment (simulated
  quantization in PyTorch, with narrow `Linear` outputs as well) and is not reproduced here.
