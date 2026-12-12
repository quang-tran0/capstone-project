# KV260 board measurements, 2026-12-12

Measured on the team's KV260 over JTAG from an i7-10750H laptop (Windows 11). Data-log entries
D001–D009 in [`docs/research/data-log.md`](../../docs/research/data-log.md).

## Setup

- **Source:** commit `670e0a0` (branch `dev`); the RTL and the runner sources did not change up
  to `9c10ca6`. Later lint commits add `begin`/`end` to the RTL and rewrite a few C statements
  without changing the netlist or the bit-exact results. Three host tools carried Windows fixes
  that are committed together with this folder (`hw/bd/build_system.tcl`: paths with spaces;
  `sw/host/tpu_jtag.py`: `xsdb.bat`, POSIX paths; `sw/host/bench.py`: CPU name on Windows).
- **Bitstream:** rebuilt on this laptop with `hw/bd/build_system.tcl` (Vivado 2025.1, win64),
  md5 `5d80c727b1fa0eb30eb82ccc50d2d46d`; XSA md5 `c8e78a4ff6ac01e00552fa32fb004fa8`. Timing and
  utilization of this build: `synth_system/` (also in `hw/synth/reports/system/`).
- **Runner:** bare-metal `sw/build/tpu_runner.elf` on A53 core 0 at 1333 MHz, built with
  `make -C sw` (aarch64-none-elf GCC 13.3.0), md5 `d587c234bf115c8c7455d3d9422b8289`; map file
  `tpu_runner.map`.
- **PL clock:** 200 MHz. **Board timer:** PS timer at 99.999 MHz and the PL `CYCLES` register;
  JTAG time is never included in a board latency.
- **Model:** `paraphrase-multilingual-MiniLM-L12-v2`, model image built by
  `sw/host/model_image.py` from the FP32 ONNX graph.
- **Host software:** Python 3.12.10, NumPy 2.5.4, PyTorch 2.15.0+cpu, ONNX Runtime 1.32.0,
  transformers 5.22.0. Details: `environment.txt`.

Every embedding and every GEMM result measured on the board was compared bit for bit with the
NumPy golden model (`model/golden/`): **all bit-exact** (6 + 79 + 226 + 310 + 138 sentences,
105 + 308 synthetic jobs, every GEMM of the 12 layers).

## Files

| File | Command | Content |
| --- | --- | --- |
| `bench.json`, `bench.log` | `python sw/host/bench.py --no-load --json results/2026-12-12-kv260-board/bench.json` | 6 sentences (8–127 tokens): PS+PL, ARM only, laptop baselines; PS/PL breakdown; cosine with FP32. Same format as `sw/results/bench.json` |
| `rag_process.json`, `rag.log` | `python sw/host/rag_demo.py --doc sw/data/ch3_EN_BK_Process.clean.txt --check --torch --json ...` | RAG over 76 chunks and 3 queries: per-chunk latency, breakdown, ranking, cosine with FP32 |
| `check_model.txt` | `python sw/host/check_model.py --no-load` | Every GEMM of one sentence (12 layers) on the PL, cycles per job type |
| `sweep_tokens.csv/json`, `.log` | `python sw/host/sweep.py tokens <folder>` | Latency vs length (69 lengths, 2–128), PS+PL × 3 and ARM only at 19 lengths; breakdown of 12 operations, per layer and per job type (cycles, ms, bytes); cosine with FP32 |
| `sweep_arm.csv`, `.log` | `python sw/host/sweep.py arm <folder>` | PS+PL and ARM only at the same lengths (whole-sentence speed-up curve) |
| `repeat_runs.csv`, `repeat_summary.csv`, `repeat.json`, `sweep_repeat.log` | `python sw/host/sweep.py repeat <folder>` | Repeatability: 128-token sentence × 100, the 6 bench sentences × 30 (PS+PL) and × 5 (ARM only); mean, std, min, max, 95 % CI, sentences/s |
| `sysmon.csv` | (same run) | PS and PL die temperature, PL VCCINT, VCCAUX, VCCBRAM, read over JTAG during the runs |
| `sweep_gemm.csv/json`, `.log` | `python sw/host/sweep.py gemm <folder>` | Synthetic GEMM jobs along each axis K, N, M, batch (35 shapes × 3) |
| `grid_gemm.csv/json`, `sweep_grid.log` | `python sw/host/sweep.py grid <folder>` | K × N grid (10 × 9, M = 128, × 2) and M = 1..128 (K = N = 384): cycles, array efficiency, GMAC/s (PL only and whole job), ops/byte |
| `test_tokenizer.txt`, `test_minilm*.txt` | `python sw/host/test_tokenizer.py`, `test_minilm.py [--cpu]` | Host build of the C tokenizer and `minilm.c` against Hugging Face and the golden model |
| `synth_system/` | `vivado -mode batch -source hw/bd/build_system.tcl` | Post-route timing and utilization of the measured bitstream |
| `power/` | `power/power.tcl` on the routed design | Vivado power **estimate** (vectorless and 25 %/50 % toggle), not a measurement |

The laptop baselines measured on this day (`sweep_laptop.*`) were taken while the laptop was
busy and are not kept; the clean run is in [`../2026-12-13-host-cpu-gpu/`](../2026-12-13-host-cpu-gpu/).

## Main numbers

- **Sentence latency (PS+PL), mean ± std:** 8 tokens 26.765 ± 0.016 ms; 64 tokens
  171.41 ± 0.03 ms; 127 tokens 390.40 ± 0.04 ms; 128 tokens 390.80 ± 0.04 ms (n = 100). About
  3.06 ms per token. ARM only, 127 tokens: 7421.2 ± 0.13 ms.
- **Whole-sentence speed-up (ARM only / PS+PL):** 56× at 2 tokens, down to 19× at 128 tokens,
  because the PS part is the same in both modes. GEMM alone: about 99–101×.
- **Breakdown at 128 tokens (ms):** quantize 102.3, softmax 56.4, LayerNorm 41.5, GELU 41.0,
  result unpacking 38.6, stream packing 30.1, residual 7.8, GEMM on the PL 66.7, cache
  maintenance 4.9. The PS takes about 82 % of the time.
- **GEMM on the PL (peak 256 MAC/cycle = 51.2 GMAC/s):** best K = N = 1536, M = 128:
  49.0 GMAC/s, array efficiency 95.7 % (47.2 GMAC/s with DMA and cache maintenance). K = 384
  (MiniLM): about 85 %. K = 16: 24 %. Below M = 16 a tile is partly empty (cycles step every
  16 rows).
- **Accuracy:** cosine with PyTorch FP32 over 69 lengths: minimum 0.99144 (2 tokens, only
  [CLS] [SEP]), mean 0.99865. RAG, 79 sentences: minimum 0.99518, mean 0.99837, 21 below 0.998;
  the top-1 chunk matches FP32 for all 3 queries.
- **Temperature:** PS 33.0 → 35.4 °C, PL 33.1 → 33.8 °C under continuous runs.
- **Timing and resources of this bitstream:** 200 MHz, WNS 0.465 ns, WHS 0.010 ns; LUT 19,023
  (16.24 %), FF 21,183 (9.04 %), DSP 304 (24.36 %), BRAM 5 (3.47 %), URAM 8 (12.50 %). The build
  committed before (Linux) had WNS 0.240 ns: same RTL, another place-and-route run.
- **Power estimate (Vivado, vectorless, confidence Medium):** whole device 3.46 W; PS8 2.55 W;
  PL about 0.91 W (0.61 W dynamic, 0.31 W static). A paper needs a measured power.

## Notes

- Writing the 126 MB model image over JTAG takes about 170 s (about 0.73 MB/s).
  `check_model.py` writes its jobs over the weights in DDR; the next run detects this by
  checksum and writes the image again.
- `host_roundtrip_ms` in the JSON files is the time of the JTAG debug path, not a board latency.
