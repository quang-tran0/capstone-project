# Quantized multilingual MiniLM reference

This directory contains the CPU mathematical reference for
`paraphrase-multilingual-MiniLM-L12-v2`. Hugging Face FP32 is used only as the
accuracy baseline. `QuantizedMiniLM` loads `model.safetensors` directly and
implements embeddings, all 12 BERT encoder layers, attention, and masked mean
pooling without calling Hugging Face or ONNX during its forward pass.

## Local setup

The model path defaults to `models/paraphrase-multilingual-MiniLM-L12-v2` and
can be overridden with `--model-path` or `MINILM_MODEL_PATH`. All Hugging Face
loads use `local_files_only=True`; the scripts never download model files.

Install/synchronize the Python 3.12 environment, from the repository root
(the project file is `sw/pyproject.toml`):

```bash
uv sync --project sw
```

## Integer datapath

- Weights: signed symmetric INT8, per-output-channel for linear layers and
  per-row for embedding tables.
- Activations: static symmetric per-tensor INT8 (`w8a8`) or INT16 (`w8a16`).
- Accumulators: INT32 for W8A8 and INT64 for W8A16, followed by fixed Q30
  requantization.
- Bias: integer in the activation-scale × weight-scale accumulator domain.
- Attention: integer Q/K/V, integer dot products, fixed-point `1/sqrt(32)`, an
  integer mask, Q30 exponential LUT Softmax, and unsigned Q15 probabilities.
- LayerNorm: integer mean/variance, integer square root, Q15 normalization,
  Q12 gamma, integer beta, and a wide affine intermediate.
- GELU: an integer lookup table prepared once for the calibrated input/output
  formats; inference performs only table lookup.
- Residuals: each operand is explicitly requantized to a calibrated common
  domain before integer addition.
- Pooling: INT64 masked sum and rounded integer division. Only the returned
  embedding is dequantized for reports.

LUT and requantization constants are prepared from floating point when the
model is constructed. This is equivalent to exporting hardware constants;
the forward path itself uses integer arrays, integer arithmetic, and lookup.

## Run

```bash
uv run --project sw python sw/model_quant/hf_reference.py --model-path models/paraphrase-multilingual-MiniLM-L12-v2
uv run --project sw python sw/model_quant/calibration.py --model-path models/paraphrase-multilingual-MiniLM-L12-v2
uv run --project sw python sw/model_quant/compare.py --model-path models/paraphrase-multilingual-MiniLM-L12-v2
uv run --project sw python sw/model_quant/dump_reference.py --model-path models/paraphrase-multilingual-MiniLM-L12-v2
uv run --project sw pytest sw/model_quant/tests -v
```

Calibration uses nine deterministic English/Vietnamese sentences and records
min, max, mean, standard deviation, percentiles, and absolute maximum for the
important intermediate tensors. Static ranges use measured absolute maximum
plus 5% headroom. `compare.py` evaluates both W8A8 and W8A16, writes final and
layer/operator metrics to `outputs/comparison.json`, and exports the selected
W8A16 formats to `outputs/quant_config.json`.

Generated calibration data, NumPy tensor dumps, and reports are ignored by
Git. `dump_reference.py` can recreate them deterministically.

## Measured accuracy

On the nine bundled English/Vietnamese sentences, the W8A8 baseline has final
cosine similarity `0.25939966` and RMSE `0.24709472`, so it is not suitable.
The calibrated W8A16 configuration has cosine similarity `0.99989136`, mean
absolute error `0.00277727`, RMSE `0.00351018`, and maximum absolute error
`0.01471723`. The similar bilingual pair changes cosine by `0.00000368`; the
dissimilar pair changes it by `0.00105130`. The largest intermediate RMSE is
the layer 8 attention score (`0.03667850`, cosine `0.99979466`). These values
are reproducible in `outputs/comparison.json` rather than committed.

## Numerical limitations and future work

The W8A8 result shows that activation precision, rather than weight storage,
is the dominant sensitivity for this calibration set. W8A16 retains INT8
weights while selectively widening activations and accumulators.
The LUTs are intentionally direct tables rather than compressed polynomial or
piecewise approximations; later hardware work can measure smaller LUTs against
this reference before translating the chosen formats to RTL. No RTL is
implemented or modified in this phase.
