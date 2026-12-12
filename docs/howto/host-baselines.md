# Measure the CPU and GPU baselines on a host machine

- Last verified: 2026-12-13, by tienhwng, on a laptop with an Intel Core i7-10750H (6 cores,
  12 threads), an NVIDIA GeForce GTX 1650 Ti (4 GB, driver 621.47), 16 GB RAM, Windows 11
- Tools: Python 3.12 with uv 0.13; CPU environment `model/.venv` (`model/requirements.txt`:
  PyTorch 2.15.0+cpu, ONNX Runtime 1.32.0, transformers 5.22.0); GPU environment
  `model/.venv-gpu` (PyTorch 2.14.1+cu130, onnxruntime-gpu 1.32.0 with the CUDA and cuDNN
  wheels)

## Before you start

- The pre-trained model downloaded from Hugging Face in
  `pretrained/paraphrase-multilingual-MiniLM-L12-v2/` (FP32 graph `onnx/model.onnx`, INT8 graph
  `onnx/model_quint8_avx2.onnx`; paths in `model/golden/config.py`), and the tokenizer of
  `onnx-community/paraphrase-multilingual-MiniLM-L12-v2-ONNX` in the Hugging Face cache. The
  scripts never download anything.
- For the GPU: an NVIDIA driver recent enough for CUDA 13 (`nvidia-smi` shows `CUDA Version:
  13.x`). PyTorch 2.15.0 has no CUDA wheel at the time of writing; 2.14.1+cu130 is the newest.

## Steps

1. CPU environment (from the repo root):

   ```bash
   uv venv model/.venv --python 3.12
   uv pip install --python model/.venv -r model/requirements.txt
   ```

2. GPU environment, kept apart so that the CPU numbers are not taken with another PyTorch:

   ```bash
   uv venv model/.venv-gpu --python 3.12
   grep -v '^torch==' model/requirements.txt > /tmp/req-gpu.txt
   uv pip install --python model/.venv-gpu torch==2.14.1 --index-url https://download.pytorch.org/whl/cu130
   uv pip install --python model/.venv-gpu -r /tmp/req-gpu.txt
   uv pip install --python model/.venv-gpu "onnxruntime-gpu[cuda,cudnn]==1.32.0"
   ```

   Expected: `model/.venv-gpu/Scripts/python -c "import torch; print(torch.cuda.is_available())"`
   prints `True`, and `onnxruntime.get_available_providers()` lists `CUDAExecutionProvider`.
3. Make the machine idle: mains power, the fastest power plan, no build, simulation, download,
   browser or indexing running. Check with the Task Manager (or `Get-Counter
   '\Processor(_Total)\% Processor Time'`) that the CPU load stays under a few percent.
4. Run the sweeps, one after the other, never two at once:

   ```bash
   export PYTHONUTF8=1                       # Windows: the tokenizer files are UTF-8
   model/.venv/Scripts/python -u sw/host/sweep.py laptop results/<date>-host-cpu-gpu
   model/.venv-gpu/Scripts/python -u sw/host/sweep.py gpu results/<date>-host-cpu-gpu
   ```

   `laptop`: 19 lengths (2–128 tokens) × PyTorch FP32, PyTorch dynamic INT8, ONNX Runtime INT8
   × 1 thread, all physical cores and all logical CPUs, 30 timed runs after 3 warm-up runs; then
   batches of 1–32 sentences of 128 tokens. `gpu`: the same lengths with PyTorch FP32, FP16 and
   ONNX Runtime CUDA, then batches of 1–64; at least 50 runs and 2 s per point, with the board
   power sampled by `nvidia-smi` every 100 ms. On Linux use `.venv/bin/python`.
5. Write a `README.md` in the output folder (machine, commit, commands) and an entry in
   `docs/research/data-log.md`; then `python sw/host/plot_results.py` regenerates the chart data
   and the table of the report.

## Check that it worked

- Each stage prints one line per length and per batch and ends without a traceback; the folder
  holds `sweep_laptop.csv/json` and `sweep_gpu.csv/json`.
- `cos_fp32` is 1.0 (within 1e-6) for the FP32 engines and about 0.92–0.99 for the INT8 ones.

## Problems met and fixes

| Symptom | Cause | Fix |
| --- | --- | --- |
| `UnicodeDecodeError: 'charmap' codec` in the tokenizer tests | Windows default code page | `export PYTHONUTF8=1` (or `python -X utf8`) |
| `ImportError: attempted relative import` for `check_gemm_job.py` | Run as a script | `python -m model.golden.check_gemm_job` from the repo root |
| `ValueError: dict contains fields not in fieldnames` when writing the GPU CSV | Rows with different keys (throughput rows have `energy_mj_per_sentence`) | `write_csv` in `sweep.py` takes the union of the keys |
| GPU power `nan` for short points | A point shorter than the 100 ms `nvidia-smi` period has no sample | Each GPU point runs for at least 2 s |
| ONNX Runtime prints `VerifyEachNodeIsAssignedToAnEp` | A few shape nodes run on the CPU provider | Expected; the session still uses `CUDAExecutionProvider` (checked in `sweep.py`) |
| Laptop numbers spread by tens of percent between runs | Turbo clock and background load | Idle machine, mains power; report medians with p10/p90 |

## Related

- Raw results: [`results/`](../../results/README.md); data log:
  [`docs/research/data-log.md`](../research/data-log.md)
- Board measurements: `sw/host/bench.py`, `sw/host/sweep.py` (board stages)
