# KV260 board measurements, 2026-12-13 (final run)

Final measurement of the MVP on the team's KV260 over JTAG from an i7-10750H laptop (Windows 11).
It repeats the runs of [`../2026-12-12-kv260-board/`](../2026-12-12-kv260-board/) with the runner
built from the current sources, and adds the first **measured** power of the board (INA260 sensor
of the K26 SOM). Data-log entries D012–D013 in
[`docs/research/data-log.md`](../../docs/research/data-log.md).

## Setup

- **Source:** commit `06f2284` (branch `dev`); RTL and runner sources as in that commit.
  `sw/host/power.py` is new and is committed together with this folder. Details:
  `environment.txt`.
- **Bitstream:** the one measured on 2026-12-12, md5 `5d80c727b1fa0eb30eb82ccc50d2d46d`. A rebuild
  from `06f2284` on the same laptop the same day (`hw/bd/build_system.tcl`, md5
  `1a7103dbb8ec31a6251f8643f919016d`) differs from it in 5 bytes, all in the bitstream header
  (build date): the configuration data are identical, and so are the timing and utilization
  reports (`hw/synth/reports/system/`, WNS 0.465 ns, WHS 0.010 ns, LUT 19,023). `rag_demo.py`
  reloads the board from `hw/bd/out/`, so the RAG run used the rebuilt file.
- **Runner:** `sw/build/tpu_runner.elf` built with `make -C sw` from `06f2284` (includes the
  clang-tidy fixes of `027db28`), md5 `a1d1cea26f26f75e72a1558dd00d1134`; map file
  `tpu_runner.map`.
- **PL clock:** 200 MHz. **Board timer:** PS timer (99.999 MHz) and the PL `CYCLES` register;
  JTAG time is never part of a board latency.
- **Host software:** Python 3.12.10, NumPy 2.5.4, PyTorch 2.15.0+cpu, ONNX Runtime 1.32.0,
  transformers 5.22.0. While the board ran, the laptop also ran the benchmark evaluation of
  [`../2026-12-13-accuracy-benchmarks/`](../2026-12-13-accuracy-benchmarks/) and a Vivado build;
  this does not change board times (board timer), but the laptop columns of `bench.log` are not
  clean baselines (use [`../2026-12-13-host-cpu-gpu/`](../2026-12-13-host-cpu-gpu/)).

Every embedding and every GEMM result measured on the board was compared bit for bit with the
NumPy golden model (`model/golden/`): **all bit-exact**.

## Files

| File | Command | Content |
| --- | --- | --- |
| `power/`, `power.log` | `python sw/host/power.py results/2026-12-13-kv260-board/power --runs-pspl 20 --runs-arm 3 --idle-s 20` | SOM power from the INA260 (PS I2C1, 0x40) read over JTAG: idle (before, middle, after), 1023 back-to-back GEMM jobs × 8 batches for each of the 6 job shapes of a layer at 128 tokens, 20 sentences of 128 tokens PS+PL, 3 ARM only. `power_samples.csv` (every sample), `power_gemm.csv`, `power_runs.csv`, `power_summary.csv`, `power.json` (method in the script docstring) |
| `bench.json`, `bench.log` | `python sw/host/bench.py --no-load --json results/2026-12-13-kv260-board/bench.json` | 6 sentences (8–127 tokens): PS+PL, ARM only, PS/PL split, cosine with FP32 |
| `sweep_tokens.*` | `python sw/host/sweep.py tokens results/2026-12-13-kv260-board` | Latency vs length, 69 lengths × 3 (PS+PL) and ARM only at 19 lengths, breakdown per step, layer and job |
| `repeat_*`, `sysmon.csv`, `sweep_repeat.log` | `python sw/host/sweep.py repeat results/2026-12-13-kv260-board` | 128 tokens × 100, 6 sentences × 30 (PS+PL) and × 5 (ARM only); SYSMON during the runs |
| `sweep_gemm.*` | `python sw/host/sweep.py gemm results/2026-12-13-kv260-board` | Synthetic GEMM jobs along K, N, M, batch (35 shapes × 3) |
| `grid_gemm.*`, `sweep_grid.log` | `python sw/host/sweep.py grid results/2026-12-13-kv260-board` | K × N grid (M = 128) and M = 1..128 |
| `check_model.txt` | `python sw/host/check_model.py --no-load` | Every GEMM of one sentence (12 layers) on the PL |
| `rag_process.json`, `rag.log` | `python sw/host/rag_demo.py --doc sw/data/ch3_EN_BK_Process.clean.txt --check --torch --json results/2026-12-13-kv260-board/rag_process.json` | RAG over 76 chunks and the default query (reloads bitstream and runner) |

Order of the runs: power (first attempt discarded, see Notes), bench, tokens, repeat, gemm, grid,
check_model, power, RAG. `check_model.py` writes over the weights in DDR; the next script finds
this by checksum and writes the model image again.

## Main numbers

- **Repeatability against 2026-12-12:** 128 tokens 390.815 ms (n = 100; 12-12: 390.798 ms);
  every mean of `repeat_summary.csv` within 0.012 % of 12-12. Best GEMM K = N = 1536, M = 128:
  array efficiency 95.79 %, 49.04 GMAC/s, identical. Cycles of single jobs differ by up to
  1.2 % between the two days (DMA and DDR timing).
- **Power, SOM (INA260, 5.04 V):** idle 3.734 W (std 0.010 W). GEMM jobs back to back
  (`power_gemm.csv`, mean of 8 batches, spread between batches ≤ 0.005 W):

  | Job (M × K × N × batch) | ms/job | GMAC/s | SOM W | above idle | mJ/job |
  | --- | --- | --- | --- | --- | --- |
  | QKV 128×384×1152×1 | 1.368 | 41.4 | 4.147 | +0.41 | 5.67 |
  | attention out 128×384×384×1 | 0.473 | 39.9 | 4.143 | +0.41 | 1.96 |
  | FFN up 128×384×1536×1 | 1.816 | 41.6 | 4.147 | +0.41 | 7.53 |
  | FFN down 128×1536×384×1 | 1.665 | 45.3 | 4.115 | +0.38 | 6.85 |
  | scores 128×32×128×12 | 0.433 | 14.5 | 4.260 | +0.53 | 1.84 |
  | context 128×128×32×12 | 0.282 | 22.3 | 4.153 | +0.42 | 1.17 |

  A sentence of 128 tokens: PS+PL 3.902 W × 390.81 ms = **1.52 J**; ARM only 3.700 W ×
  7423.6 ms = **27.5 J** (18×). The ARM-only mode draws slightly less than idle, because the idle
  runner also spins on core 0.
- **RAG:** 76 chunks (19–127 tokens, 57.1–390.6 ms on the board) and 1 query: all 77 embeddings
  and every score bit-exact with NumPy; cosine with PyTorch FP32 min 0.99518, mean 0.99834,
  21 below 0.998; top-1 chunk the same as FP32. (12-12 ran 3 queries, 79 embeddings, same
  minimum.)
- **Temperature:** PS 30.8–33.9 °C, PL 30.7–31.4 °C during the power run (`power.json`).

## Notes

- The INA260 measures the 5 V input of the SOM (Zynq device, DDR4, SOM regulators), not the
  carrier card or the fan. It was read at its power-on configuration (1.1 ms conversion, no
  averaging); a sample takes about 10 ms over JTAG. The power register (10 mW LSB) agrees with
  V × I (`power.json`, `check`).
- **Discarded run:** the first power run put the GEMM streams at `DATA_ADDR` (0x20000000), which
  is also where the model image keeps its weights; the sentences measured after it were therefore
  not bit-exact (wrong weights, not a hardware fault). `power.py` now uses `JOB_DATA_ADDR`
  (0x50000000), as `sweep.py gemm` does, and the run was repeated; only the repeated run is kept.
- `host_roundtrip_ms` in the JSON files is the time of the JTAG debug path, not a board latency.
