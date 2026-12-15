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
| D012 | 2026-12-13 | `06f2284`+ | Final board run: bench, latency vs length, repeatability, GEMM sweeps, all GEMMs of one sentence, RAG; runner rebuilt from current sources | `results/2026-12-13-kv260-board/` | All bit-exact; 128 tokens 390.815 ms (n = 100), every repeat mean within 0.012 % of D006; best GEMM 95.79 %, 49.04 GMAC/s as D008; RAG 77 embeddings, cosine min 0.99518 |
| D013 | 2026-12-13 | `06f2284`+ | **Measured** SOM power (INA260 on the K26, read over JTAG): idle, 6 GEMM job shapes × 8 batches of 1023 jobs, 128-token sentence PS+PL × 20 and ARM only × 3 | `results/2026-12-13-kv260-board/power/` | Idle 3.734 W; GEMM 4.12–4.26 W (+0.38 to +0.53 W), FFN down 45.3 GMAC/s at 4.115 W; sentence 1.52 J (PS+PL) vs 27.5 J (ARM only) |
| D014 | 2026-12-13 | `06f2284`+ | Accuracy on public benchmarks (golden model = board arithmetic, run on the PC): STS-B multilingual en/de/es/fr/zh (1379 pairs each) and Tatoeba vie/deu/cmn–eng (1000 pairs each), against fp32, ONNX Runtime INT8 and PyTorch dynamic INT8 | `results/2026-12-13-accuracy-benchmarks/` | STS Spearman within 0.04–0.12 points of fp32 (ORT INT8 0.24–0.59, PyTorch INT8 0.14–1.06 below); Tatoeba Recall@1 within 0.10 points; cosine with fp32 mean 0.99940, min 0.99354, 0.3 % of 18,506 sentences below 0.998 (ORT INT8 78.4 %) |
| D015 | 2026-12-14 | `06f2284`+ | Ablation: D014 benchmarks with a per-tensor-scale variant of the golden model (one scale per activation, Q, K, V and weight tensor; embedding rows unchanged), PC only | `results/2026-12-14-accuracy-per-tensor/` | Cosine with fp32 mean 0.97450, min 0.70921, 100 % of sentences below 0.998 (design: 0.99940, 0.99354, 0.3 %); STS Spearman −0.73 to +0.16 points vs fp32; Tatoeba Recall@1 up to 0.70 points below; close to PyTorch INT8, below ORT INT8 |
| D016 | 2026-12-15 | `77a0110` | Golden model vs PyTorch float32 on a Vietnamese retrieval example (1 query, 21 passages), PC only; repeat of the untracked `model/report.md` | `results/2026-12-15-accuracy-rag-example/report.md` | 22 embeddings: cosine min 0.998461, mean 0.99923; score error mean 0.00456, max 0.01058; best passage and first 11 ranks identical; per layer cosine ≥ 0.999056 |
| D017 | 2026-12-15 | `58f2ba2` | Code coverage of the block regression (149 runs, Vivado xsim 2025.1, statement/branch/condition), modules as configured in the TPU top | `results/2026-12-15-coverage-xsim/coverage_design.csv` | 149/149 pass; statements 781/785 (99.5 %), branches 316/319 (99.1 %), conditions 236/242 (97.5 %); uncovered items are parameter checks, an FSM default, one redundant guard, one rescale condition covered in its own tests; toggle not used (incomplete in xsim) |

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

### D012–D013: KV260 board, final run, 2026-12-13

- **Commit:** `06f2284` on `dev`, with `sw/host/power.py` (md5
  `e6891bd4839c518257ee07cbb9a9d8af`), committed together with the raw output.
- **Build:** bitstream of D001 (md5 `5d80c727b1fa0eb30eb82ccc50d2d46d`); a rebuild from
  `06f2284` differs only in the 5 header bytes of the build date. Runner rebuilt from `06f2284`,
  md5 `a1d1cea26f26f75e72a1558dd00d1134`. Details in `results/2026-12-13-kv260-board/environment.txt`.
- **Setup:** as D001–D009. Power: TI INA260 at PS I2C1 address 0x40 on the K26 SOM, 5 V input of
  the SOM (Zynq device, DDR4, SOM regulators; not the carrier card or the fan), power-on
  configuration (1.1 ms conversion, no averaging), one sample about every 10 ms over JTAG.
- **Commands and files:** listed in
  [`results/2026-12-13-kv260-board/README.md`](../../results/2026-12-13-kv260-board/README.md).
- **Caveats:** a first power run wrote its GEMM streams over the model weights in DDR and was
  discarded (README, Notes). The laptop ran other jobs during the board runs; board times come
  from the board timer, but the laptop columns of `bench.log` are not baselines.

### D014: accuracy on public benchmarks, 2026-12-13

- **Commit:** `06f2284` on `dev`, with `sw/host/accuracy.py` (md5
  `b852f54aa8cd83b023ec6e973da00997`), committed together with the raw output.
- **Build:** no board build. The golden model stands for the board, which is bit-exact with it on
  every sentence tested (D001–D003, D012); these sentences were not run on the board.
- **Setup:** i7-10750H laptop, Windows 11, Python 3.12.10, PyTorch 2.15.0+cpu, ONNX Runtime
  1.32.0; one sentence at a time, at most 128 tokens. Data from Hugging Face
  `PhilipMay/stsb_multi_mt` (revision `3acaa3dd8c91649e0b8e627ffad891f059e47c8c`) and
  `mteb/tatoeba-bitext-mining` (revision `4f65d2990c55534b6aa84eeb7da78b1f13c97426`), test splits.
- **Commands and files:** listed in
  [`results/2026-12-13-accuracy-benchmarks/README.md`](../../results/2026-12-13-accuracy-benchmarks/README.md).
- **Caveats:** the sentences are short (mean 15.9 tokens, max 105, 7 of 64 tokens or more), so
  they do not cover the long chunks where D002/D012 found cosines below 0.998. Tatoeba
  differences between engines are a few searches out of 2000. Citations verified on 2026-12-15
  (ACL Anthology, GitHub, Hugging Face): STS benchmark, Cer et al., SemEval-2017, DOI
  10.18653/v1/S17-2001; multilingual version, P. May, 2021, machine-translated with DeepL;
  Tatoeba, Artetxe and Schwenk, TACL 7, DOI 10.1162/tacl_a_00288; MTEB, Muennighoff et al.,
  EACL 2023, DOI 10.18653/v1/2023.eacl-main.148.

### D015: per-tensor-scale ablation on the benchmarks, 2026-12-14

- **Commit:** `06f2284` on `dev` when the run started (`model/golden/` unchanged since
  `0f854b1`), with `sw/host/accuracy_per_tensor.py` (md5 `679431c2fc29249fca63e0401729ed9f`)
  committed together with the raw output; `sw/host/accuracy.py` as in D014.
- **Build:** no board build. The variant is a software experiment, not the board's arithmetic.
- **Setup:** as D014 (same machine, software, data and engines); only the golden-model workers
  are patched to use one scale per tensor for activations, Q, K, V and `Linear` weights.
- **Commands and files:** listed in
  [`results/2026-12-14-accuracy-per-tensor/README.md`](../../results/2026-12-14-accuracy-per-tensor/README.md).
- **Caveats:** same short sentences as D014. ONNX Runtime INT8 uses unsigned activations with a
  zero point, which this ablation does not test, so it does not explain the gap to that library.

### D016: golden model vs float32 on the retrieval example, 2026-12-15

- **Commit:** `77a0110` on `dev`; `model/golden/` unchanged since `0f854b1`; `model/main.py`
  md5 `2df68816046ee4dc3a745923d5f3baf4`.
- **Build:** no board build; PC only (i7-10750H laptop, Windows 11, Python 3.12.10, PyTorch
  2.15.0+cpu, transformers 5.22.0, NumPy 2.5.4).
- **Command and files:**
  [`results/2026-12-15-accuracy-rag-example/README.md`](../../results/2026-12-15-accuracy-rag-example/README.md).
- **Caveats:** one short query (10 tokens) and 21 passages; the output is byte-identical to the
  earlier local `model/report.md` that the report's table `tab:accuracy` was first taken from.

### D017: code coverage of the block regression, 2026-12-15

- **Commit:** `58f2ba2` on `dev`, with the coverage option of `hw/sim/xsim_regress.sh` and
  `hw/sim/xsim_cov_summary.py` committed together with the raw output.
- **Build:** no board build; simulation only (i7-10750H laptop, Windows 11, Vivado Simulator
  2025.1, `-cc_type sbct`).
- **Commands and files:**
  [`results/2026-12-15-coverage-xsim/README.md`](../../results/2026-12-15-coverage-xsim/README.md).
- **Caveats:** one report per parameter set (xcrg cannot merge them); the design figures come from
  the default parameter set, which holds the real instances of every block. Toggle coverage was
  recorded but is incomplete in xsim and is not used.

## Wanted

The list is in decision 0005, "Data the paper needs", and in section 3 of
[`related-work.md`](related-work.md).
