# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

HCMUT capstone project (Computer Engineering Project, committee 5CC, semester 261): an FPGA
accelerator for the sentence-embedding model `paraphrase-multilingual-MiniLM-L12-v2` (12 BERT
encoder layers, hidden size 384, sequence length up to 128) on the Kria KV260
(`xck26-sfvc784-2LV-c`, target clock 200 MHz), used for RAG scoring.

The PS (ARM, PYNQ on Ubuntu) runs the model and sends every matrix product to the PL as a **GEMM
job** over AXI4-Stream (through a Xilinx `axi_dma`), configured over AXI4-Lite. The PL computes
`C = rescale(A × B) + bias` in INT8 with Q.16 outputs; LayerNorm, softmax, GELU and quantization
stay in software for the MVP (moving them to the PL is a stretch goal).

The work has four layers, and they must stay consistent with each other:

| Layer | Location | Role |
| --- | --- | --- |
| Golden model | `model/numpy/` | Bit-exact integer simulation of the FPGA datapath. RTL must match it. `gemm_job.py` is the reference for one GEMM job. |
| RTL | `hw/rtl/` | SystemVerilog implementation of the PL core (`tpu_top`). |
| Design specification | `docs/draft/` (LaTeX, `draft.pdf`) | Specifies every block: interface, operation, requirements, results. |
| Float baseline | `model/pytorch/`, `model/main.py` | Float32 reference and NumPy-vs-PyTorch report (`model/report.md`). |

`docs/report/` is the capstone report (see Documents). `docs/guide/` explains the integer
arithmetic in Vietnamese. `docs/hw/00 - Hardware Index.md` is the module status table.

`model/model_quant/` is a separate, earlier-stage CPU study of a different scheme (static per-tensor
W8A16, Q30 requantization, calibration-based). It is not the golden model for the RTL, so do not
take bit widths or formats from it. It is being moved there from `sw/` and is not tracked yet; its
scripts and README still use `sw/model_quant` paths. `sw/src`, `sw/include` and `sw/drivers` are
still empty.

## Rules

### Every RTL change: post-route timing and utilization

Any added or changed file in `hw/rtl/` needs a Vivado post-place-and-route check on the KV260 part
at the design's target clock, with `make synth` (extend `hw/synth/run_ooc.tcl` if the change is
not covered yet). Before reporting the work as done:

- Check setup, hold and pulse width in `timing_target.rpt`. Report the clock, WNS/TNS, WHS/THS and
  the report path.
- Report post-route LUT, FF, DSP, BRAM, URAM (and any other resource used): count and percentage
  of the target device, with the path of `utilization.rpt`.
- Never lower the clock to make timing pass.
- If the run could not be done, say why and do not claim that timing is met.
- This is a timing check for the target FPGA, not a test on the board.

### Official RTL only

Only files listed in `hw/rtl/rtl.f` are official RTL. Reference or study code (for example earlier
`*_q16.sv` experiments) must never be added to `rtl.f`, synthesized or implemented. New official
modules are written to a spec, verified, synthesized and reported as above.

### Commits and pull requests

The repo owner (the configured git user) is the only author. Do not add `Co-Authored-By` or any
AI attribution line (such as "Generated with Claude Code") to commit messages or PR descriptions.
Commit or push only when asked.

## Commands

### RTL simulation, synthesis, documents (run `make` from the repo root)

`make` alone lists every target. The root `Makefile` forwards simulation targets to
`hw/sim/Makefile`, and on Windows it points `SHELL` at Git Bash, so it also works from PowerShell.

```bash
make build                                   # QuestaSim: compile hw/rtl/rtl.f + hw/tb/testbench.sv
make run TESTNAME=pe_random_test SEED=7      # one test from hw/testcases/ (needs build); SEED=random
make all TESTNAME=sa_clear_test RUNARG="-gSA_ROWS=3 -gSA_COLS=5"   # build + run, other shape
make run TESTNAME=... WAVE=1 && make wave    # record and open a waveform
make regress                                 # every entry of hw/sim/regress.list -> hw/sim/regress.rpt
make list                                    # available tests
make lint-rtl                                # Icarus elaborates all of rtl.f together
make check                                   # lint-rtl + regress
make lint                                    # Verible on hw/rtl + hw/sva, config/.rules.verible_lint
make lint-verilator                          # Verilator -Wall on hw/rtl, top tpu_top, config/verilator.vlt
hw/sim/xsim_wave.sh <test> [--batch]         # Vivado xsim instead of QuestaSim
```

Tests live in `hw/testcases/<block>/` (one file per test plus a `*_common.sv`), are included by
`test_factory.sv` and run in the single testbench `hw/tb/testbench.sv`. A new test is a testcase
registered in `test_factory.sv` plus a line in `hw/sim/regress.list`. New official RTL goes into
`hw/rtl/rtl.f`.

The checkout path contains a space (`Capstone Project`): quote paths in scripts.

Protocol checkers (`hw/sva/`, simulation only, never in `rtl.f`): `sva_bind.sv` binds the AXI4-Lite
and AXI4-Stream checkers to `axil_regs`, `gemm_loader` and `out_packer`, and is elaborated as a
second top (`work.sva_bind`). A run fails if its log contains `[SVA]`, even with `TEST PASSED`.
QuestaSim 10.2c (the local install) cannot compile the current RTL (`localparam` in parameter
port lists, `W'(x)` casts); xsim can.

### UVM (Vivado xsim, built-in UVM 1.2)

```bash
make uvm-build                               # compile hw/uvm/uvm.f
make uvm-run UVM_TEST=agent_random_test SEED=7 [UVM_VERBOSITY=UVM_HIGH]
make uvm-regress                             # hw/sim/uvm_regress.list -> hw/sim/uvm_regress.rpt
make uvm-list
```

`hw/uvm/axil/` and `hw/uvm/axis/` are protocol-only agents (AXI4-Lite master; AXI4-Stream master
or slave). They know nothing about the register map or the stream format, which are not frozen
yet; sequences, scoreboard and the `tpu_top` bench come once the interface spec is.
`hw/uvm/selftest/` checks the agents against a behavioural AXI4-Lite RAM and `sync_fifo`.
Keep the code within what both UVM 1.1d and 1.2 accept, and avoid constraints xsim rejects
(`size() inside {...}`); xsim ignores `cover property`. On Windows, `xsim.bat` splits arguments
at `=`, so `-testplusarg NAME=value` must go through `cmd //c '... "NAME=value"'` (as
`hw/sim/Makefile` does).

### Post-route timing and utilization

```bash
make synth BLOCK=<block> [MHZ=200]
# = vivado -mode batch -source hw/synth/run_ooc.tcl -tclargs <block> [clock_mhz], with the
#   Vivado log and journal written to hw/synth/build/ instead of the current directory
```

- Every official module is registered as a block, including `tpu_top` (the whole PL core). The
  list is at the top of `hw/synth/run_ooc.tcl`. To add a block, add an entry to its `blocks` dict,
  plus an OOC wrapper in `hw/synth/wrappers/` (registers every input, as the real driver will) and
  an XDC in `hw/synth/constraints/`.
- Reports go to `hw/synth/reports/<block>/` (`timing_target.rpt`, `utilization.rpt`,
  `utilization_hier.rpt`) and are tracked in git. Checkpoints and logs go to `hw/synth/build/`.
- Record results in the block's section of the spec (`docs/draft/`) and in
  `docs/hw/00 - Hardware Index.md`.

### Python

```bash
# model/ (golden model + float baseline): requires model/weights/model.onnx (not tracked)
uv venv model/.venv --python 3.12
uv pip install --python model/.venv -r model/requirements.txt
python model/main.py                 # interactive prompts; writes model/report.md
python model/numpy/main.py           # golden model only, prints a trace
python model/numpy/check_gemm_job.py # GEMM job reference checks
```

`model/requirements.txt` pins `transformers` 5.x. `model/pyproject.toml` / `uv.lock` belong to the
`model_quant` study and need `transformers` <5, so the two dependency sets conflict; keep them in
separate environments. Scripts never download weights: local weights are in `models/` and
`model/weights/`.

### Documents (LaTeX, pdfLaTeX + BibTeX)

```bash
make report     # docs/report/report.pdf   (= cd docs/report && latexmk)
make draft      # docs/draft/draft.pdf     (= cd docs/draft && latexmk)
make docs       # both
chktex -q -l .chktexrc main.tex   # lint, from docs/report
```

Auxiliary files go to each folder's `build/`; settings are in each `latexmkrc`.

### Cleanup

```bash
make clean            # sim (hw/sim), synth (hw/synth/build, .Xil, vivado*.jou/log), Python caches
make clean-docs       # LaTeX build/ and stray aux files in docs/report and docs/draft, keeps PDFs
make clean-docs-all   # also the PDFs and SyncTeX files
make distclean        # all of the above
```

None of them touches tracked files, `hw/synth/reports/`, `temp/`, virtual environments or weights.
Do not use `git clean -X` at the root: it would delete `.venv/`, `models/`, `model/weights/` and
the maintainer's ignored notes in `docs/`.

### Stale material to ignore

- `model/numpy/README.md` mentions `model.test_numpy_model` and `docs/integer_arithmetic.md`, which
  are not in the repo. The arithmetic write-up lives in `docs/guide/`.
- `docs/hw/pe.md` is the only per-module Markdown spec left; the other blocks are specified in
  `docs/draft/`.

## Architecture

### Number representation (spans model, RTL and docs)

- **Wide tensors** are Q.16 in 32 bits: residual stream, `Linear` outputs, LayerNorm, GELU, pooling,
  bias, beta. They share one unit, so residual addition is plain integer addition.
- **Narrow tensors** (`QTensor`) are symmetric INT8 codes in [-127, 127] plus a `Scale` of
  `m * 2^-n` (7-bit `m`, 5-bit `n`). They exist only as inputs to matrix multiplications.
- Scales sit outside the matrix-multiply sum: per column for `Linear` weights, per row for embedding
  tables, per token for activations and Q/K, per channel for V. This per-token/per-channel choice is
  what lifts embedding cosine from about 0.85 to 0.998, so do not collapse it to per-tensor.
- At runtime, only integer add/sub/mul/shift/compare/LUT are allowed. Division, sqrt, `exp` and
  floats belong only in offline preparation (`prepare_*`, `quantize_weight`, layer `__init__`).

### Golden model (`model/numpy/`)

`hwtypes/` provides `Fixed` and `Scale`: every runtime value carries a declared width and follows
HDL width-growth rules, and `.resize(bits, name=...)` is the equivalent of declaring a register
(raises on overflow by default). Bare `int64` arithmetic in the runtime path defeats this check.
`model/numpy/README.md` maps each layer to its formulas, registers, LUTs and widths.

When RTL needs to deviate (for example narrowing the ~55-bit quantizer product to fit a DSP48E2's
27x18 multiplier), change the NumPy model first so the two stay bit-exact.

### RTL (`hw/rtl/`)

All modules below exist, pass their tests and meet timing at 200 MHz out of context; the status
table and synthesis numbers are in `docs/hw/00 - Hardware Index.md`, which must be updated in the
same commit as any change to a module's status.

| Folder | Modules | Role |
| --- | --- | --- |
| `pkg/` | `tpu_pkg` | Shared parameters and types |
| `gemm/` | `pe`, `systolic_array`, `skew_buffer`, `array_drain`, `rescale_unit`, `gemm_tile` | Compute: skew → 16×16 output-stationary array → drain one row per cycle → 16 rescale units (× `m`, shift `n`, + bias; bit-exact with `Scale.rescale`) |
| `mem/` | `a_buffer`, `b_tile_buffer` | Whole A matrix of a job (URAM); ping-pong B tiles (URAM). Read latency 3. |
| `axi/` | `gemm_loader`, `out_packer`, `axil_regs` | AXIS in → buffers and row table; results → output FIFO → 128-bit AXIS out; AXI4-Lite register map (START, SOFT_RESET, STATUS, CYCLES, irq) |
| `ctrl/` | `gemm_ctrl` | Tile loops, buffer reads, tile commands, buffer release |
| `common/` | `sync_fifo` | Single-clock FIFO, show-ahead read |
| `top/` | `tpu_top` | Whole PL core: all blocks wired, AXI4-Lite + AXIS, soft reset |

- `systolic_array` does INT8 MAC only and expects **already skewed** inputs (A[i,k] enters row i
  at step k+i, B[k,j] enters column j at step k+j); `skew_buffer` provides the skew.
- `step_en` is the array-wide stall (fanout to 256 PEs, historically the critical path). `valid`
  travels with data through each stage. `acc_clear` takes effect regardless of `step_en`.
- Each weight byte is read from DDR once per job; the whole A matrix stays on chip.
- Conventions: synchronous active-low `rst_n`, one clock domain, explicit `signed`, `>>>` for signed
  right shifts, line length 100 (`config/.rules.verible_lint`).
- Write or update the block's section in `docs/draft/` before the code (requirement tables R1, R2,
  ... that the tests check by ID).

### Memory constraint

The word-embedding table (about 96 MB as INT8) and the 12 layers of weights (about 21 MB) do not fit
on-chip and must be read from DDR. Designs should assume this.

## Documents

### Capstone report (`docs/report/`)

Before writing or editing it, read `docs/report/CLAUDE.md` and the guidelines it lists in
`docs/report/guidelines/` (integrity, appearance, style, structure, LaTeX, checklist). They record
the team's decisions on layout, font, cover, header, footer, front matter and writing style; a new
standing decision from the team goes into those files in the same change.

### Design specification (`docs/draft/`)

A separate document and the main source of content for the report; the two do not have to stay in
sync. Conventions are in `docs/draft/README.md` and figure rules in `docs/draft/FIGURES.md`. On
every revision, add a row to `frontmatter/revision.tex` and bump `\docrev` in `main.tex`. The
revision history is printed only with the `draft` option.

### Integrity (both documents)

Numbers come only from the repo: `hw/synth/reports/` for timing and resources, `model/report.md`
for accuracy, `model/numpy/` for formats and widths. Cite only sources that have been verified to
exist, and only for what they contain. Never invent facts about people (acknowledgements, lenders,
committee); leave a `\note{}` instead.
