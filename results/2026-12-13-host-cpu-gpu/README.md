# Host CPU and GPU baselines, 2026-12-13

MiniLM (`paraphrase-multilingual-MiniLM-L12-v2`) embedded on a laptop processor and a laptop GPU,
to compare with the board run of [`2026-12-12-kv260-board/`](../2026-12-12-kv260-board/). Same
token ids as the board sweeps: the first tokens of the course chapter, 2 to 128 tokens. The
tokenizer is excluded everywhere.

## Setup

- **Machine:** laptop, Intel Core i7-10750H (6 cores, 12 threads), 15.8 GB RAM, NVIDIA GeForce
  GTX 1650 Ti **laptop GPU** (4 GB, driver 621.47, CUDA 13.0), Windows 11 (build 26300), on
  mains power (battery 100 %), power plan "Turbo".
- **State:** no build, simulation or other measurement running (Vivado and xsim had finished
  before the start); background load 3–8 % of the CPU (file indexer, OneDrive), GPU idle at
  about 7 W. The CPU stage ran from 02:30:48 to 02:35:54 (UTC+7), the GPU stage right after,
  from 02:36:06 to 02:42:30.
- **Commit:** `9c10ca6` plus the uncommitted work of 2026-12-13 committed together with this
  folder; `sw/host/sweep.py` md5 `b3b70e81363d3edbfe7e8e6f23ba1545`.
- **Model files:** `pretrained/paraphrase-multilingual-MiniLM-L12-v2/` (Hugging Face, unmodified):
  `onnx/model_quint8_avx2.onnx` for ONNX Runtime INT8 on the CPU, `onnx/model.onnx` for ONNX
  Runtime CUDA; the PyTorch engines use the float model of `model/float_ref/` with the same
  weights.
- **CPU environment** `model/.venv`: Python 3.12.10, PyTorch 2.15.0+cpu, ONNX Runtime 1.32.0,
  transformers 5.22.0, NumPy 2.5.4.
- **GPU environment** `model/.venv-gpu`: PyTorch 2.14.1+cu130, onnxruntime-gpu 1.32.0.
- Setup of both environments: [`docs/howto/host-baselines.md`](../../docs/howto/host-baselines.md).

## Commands

From the repo root, in Git Bash:

```bash
export PYTHONUTF8=1
model/.venv/Scripts/python.exe -u sw/host/sweep.py laptop results/2026-12-13-host-cpu-gpu > run_laptop.log 2>&1
model/.venv-gpu/Scripts/python.exe -u sw/host/sweep.py gpu results/2026-12-13-host-cpu-gpu > run_gpu.log 2>&1
python sw/host/plot_results.py    # chart data and table of the report
```

## Files

| File | Content |
| --- | --- |
| `sweep_laptop.csv` / `.json` | CPU. `kind=latency`: 19 lengths × engines `torch_fp32`, `torch_int8` (PyTorch dynamic INT8 of every `Linear`), `ort_int8` × 1, 6 and 12 threads; `kind=throughput`: batches of 1–32 sentences of 128 tokens on 6 threads. Median, p10, p90 and mean of 30 runs after 3 warm-up runs; `cos_fp32` against PyTorch FP32 on the CPU. The JSON adds the machine information. |
| `sweep_gpu.csv` / `.json` | GPU. Engines `gpu_fp32`, `gpu_fp16` (`.half()`), `ort_cuda_fp32`; latency at the 19 lengths and throughput at batches of 1–64. At least 50 runs and 2 s per point after 10 warm-up runs, `torch.cuda.synchronize()` after each run; board power, SM clock, utilization and temperature from `nvidia-smi` every 100 ms, averaged over the timed runs; `energy_mj_per_sentence` = power × time / sentences. The JSON adds the idle power (16.6 W with the CUDA context open). |
| `run_laptop.log`, `run_gpu.log` | Console output (local paths replaced by `<repo>`). |

## Main results

| | 128 tokens, batch 1 (ms, median) | Best throughput (sentences/s, 128 tokens) |
| --- | --- | --- |
| KV260 PS+PL (board run) | 390.8 | 2.56 (one at a time) |
| CPU PyTorch FP32, 1 / 6 / 12 threads | 84.1 / 37.9 / 30.1 | 31.8 (batch 4) |
| CPU PyTorch INT8, 1 / 6 / 12 threads | 65.7 / 53.3 / 71.2 | 49.9 (batch 16) |
| CPU ONNX Runtime INT8, 1 / 6 / 12 threads | 65.4 / 21.3 / 33.4 | 46.8 (batch 2) |
| GPU PyTorch FP32 | 13.4 | 216.3 (batch 8), 46.8 W |
| GPU PyTorch FP16 | 17.9 | 64.9 (batch 4) |
| GPU ONNX Runtime CUDA FP32 | 7.4 | 229.5 (batch 8), 47.6 W, 208 mJ/sentence |

- Cosine with PyTorch FP32: FP32 engines 1.0 (GPU above 0.999999), ONNX Runtime INT8 0.9916 to
  0.9982, PyTorch dynamic INT8 0.9385 to 0.9852.
- GPU: 86–91 °C during the throughput runs; SM clock about 1350 MHz in the FP32 batches (the
  laptop GPU is held well below its 2100 MHz maximum). FP16 is slower than FP32 at every batch on
  this GPU.
- The CPU numbers spread widely: for ONNX Runtime INT8 on 6 threads at 128 tokens, p10 18.7 ms
  and p90 30.5 ms; 12 threads is slower than 6 for both INT8 engines.
- Not comparable with the CPU table of the report measured on another laptop (Core Ultra 7
  255HX, `sw/results/bench.json`).
