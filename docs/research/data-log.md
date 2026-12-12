# Research data log

Every measurement that may be used in the paper (decision
[0005](../decisions/0005-aim-for-publication.md)). Add the entry in the same commit as the raw
output. A number that cannot be reproduced from its entry is not used in the paper.

Each entry gives:

- **ID**: D001, D002, ... (next free number).
- **Date** and **git commit** the measurement was made from.
- **Build**: bitstream / XSA, runner ELF, model image (how they were made).
- **Setup**: board, clock, cables, software versions, anything that affects the result.
- **Command**: exact command(s), so that the run can be repeated.
- **Raw output**: path in the repo (for example `docs/research/raw/D001.txt`).
- **Result**: the numbers, and what they show.

## Entries

| ID | Date | Commit | What was measured | Raw output | Result |
| --- | --- | --- | --- | --- | --- |
| D001 | 2026-12-12 | `670e0a0` | Latency of 6 sentences (8–127 tokens), PS+PL and ARM only, PS/PL breakdown | `results/2026-12-12-kv260-board/bench.json` | 127 tokens: 390.34 ms PS+PL, 7421.4 ms ARM only; GEMM 99–101× faster on the PL |
| D002 | 2026-12-12 | `670e0a0` | RAG over 76 chunks and 3 queries on the board | `results/2026-12-12-kv260-board/rag_process.json` | 79/79 embeddings bit-exact with the golden model; cosine with FP32 min 0.99518, mean 0.99837 |
| D003 | 2026-12-12 | `670e0a0` | Every GEMM job of one sentence (12 layers) on the PL | `results/2026-12-12-kv260-board/check_model.txt` | PASS, 1,603,173 cycles (8.02 ms) for 14 tokens |
| D004 | 2026-12-12 | `670e0a0` | Latency vs length, 69 lengths × 3 (PS+PL), breakdown per step, layer and job | `results/2026-12-12-kv260-board/sweep_tokens.csv` | 226 runs bit-exact; about 3.06 ms per token; PS takes about 82 % at 128 tokens |
| D005 | 2026-12-12 | `670e0a0` | PS+PL and ARM only at 69 lengths | `results/2026-12-12-kv260-board/sweep_arm.csv` | 138 runs bit-exact; whole-sentence speed-up 56× (2 tokens) to 19× (128 tokens) |
| D006 | 2026-12-12 | `670e0a0` | Repeatability and SYSMON | `results/2026-12-12-kv260-board/repeat_summary.csv`, `results/2026-12-12-kv260-board/sysmon.csv` | 128 tokens: 390.798 ± 0.043 ms (n = 100); 310 runs bit-exact; PS 33.0→35.4 °C, PL 33.1→33.8 °C |
| D007 | 2026-12-12 | `670e0a0` | Synthetic GEMM jobs along K, N, M, batch | `results/2026-12-12-kv260-board/sweep_gemm.csv` | 105 jobs bit-exact |
| D008 | 2026-12-12 | `670e0a0` | GEMM grid K × N (M = 128) and M = 1..128 | `results/2026-12-12-kv260-board/grid_gemm.csv` | 308 jobs bit-exact; best 49.0 GMAC/s, array efficiency 95.7 % (K = N = 1536); K = 384: about 85 % |
| D009 | 2026-12-12 | `670e0a0` | Vivado power **estimate** of the measured bitstream (not a measurement) | `results/2026-12-12-kv260-board/power/` | 3.46 W device, PS8 2.55 W, PL about 0.91 W (vectorless, confidence Medium) |
| D010 | 2026-12-13 | `9c10ca6`+ | CPU baseline, i7-10750H laptop: PyTorch FP32, PyTorch dynamic INT8, ONNX Runtime INT8 × 1/6/12 threads × 19 lengths; batches 1–32 | `results/2026-12-13-host-cpu-gpu/sweep_laptop.csv` | 128 tokens: ORT INT8 65.4 ms (1T), 21.3 ms (6T); best 49.9 sentences/s; cosine ORT INT8 ≥ 0.9916, PyTorch INT8 ≥ 0.9385 |
| D011 | 2026-12-13 | `9c10ca6`+ | GPU baseline, GTX 1650 Ti laptop GPU: PyTorch FP32, FP16, ONNX Runtime CUDA FP32 × 19 lengths; batches 1–64 with `nvidia-smi` power | `results/2026-12-13-host-cpu-gpu/sweep_gpu.csv` | 128 tokens: ORT CUDA 7.4 ms; best 229.5 sentences/s at 47.6 W (208 mJ/sentence); FP16 slower than FP32 |

## Entry details

### D001–D009: KV260 board, 2026-12-12

- **Commit:** `670e0a0` on `dev` (RTL and runner unchanged up to `9c10ca6`), with the Windows
  fixes of `hw/bd/build_system.tcl`, `sw/host/tpu_jtag.py` and `sw/host/bench.py` that are
  committed with the raw output.
- **Build:** bitstream rebuilt with `vivado -mode batch -source hw/bd/build_system.tcl`
  (Vivado 2025.1, win64), md5 `5d80c727b1fa0eb30eb82ccc50d2d46d`; runner `make -C sw`
  (aarch64-none-elf GCC 13.3.0), md5 `d587c234bf115c8c7455d3d9422b8289`; model image from
  `sw/host/model_image.py`.
- **Setup:** KV260 (`xck26-sfvc784-2LV-c`), JTAG, bare-metal runner on A53 core 0 at 1333 MHz,
  PL at 200 MHz; times from the PS timer (99.999 MHz) and the PL `CYCLES` register, JTAG
  excluded. Host: i7-10750H laptop, Windows 11, Python 3.12.10, PyTorch 2.15.0+cpu.
- **Commands and files:** listed per file in [`results/2026-12-12-kv260-board/README.md`](../../results/2026-12-12-kv260-board/README.md).
- **Checks:** every embedding and GEMM result compared bit for bit with `model/golden/`.

### D010–D011: host CPU and GPU baselines, 2026-12-13

- **Commit:** `9c10ca6` plus the work committed together with the raw output (`sw/host/sweep.py`
  md5 `b3b70e81363d3edbfe7e8e6f23ba1545`).
- **Machine:** i7-10750H (6 cores, 12 threads), GTX 1650 Ti laptop GPU (4 GB, driver 621.47),
  Windows 11, mains power, power plan "Turbo", no other job (background CPU load 3–8 %).
- **Software:** CPU PyTorch 2.15.0+cpu, ONNX Runtime 1.32.0; GPU PyTorch 2.14.1+cu130,
  onnxruntime-gpu 1.32.0. Model files from `pretrained/` (Hugging Face, unmodified).
- **Commands:** `sw/host/sweep.py laptop` and `sw/host/sweep.py gpu`, details in
  [`results/2026-12-13-host-cpu-gpu/README.md`](../../results/2026-12-13-host-cpu-gpu/README.md); setup in
  [`docs/howto/host-baselines.md`](../howto/host-baselines.md).
- **Caveats:** a laptop GPU, thermally limited (86–91 °C, SM clock about 1350 MHz); CPU spread
  large (p10/p90 in the CSV). GPU power is the board power reported by the driver, not a meter.

## Wanted

The list is in decision 0005, "Data the paper needs", and in section 3 of
[`related-work.md`](related-work.md).
