# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

HCMUT capstone project (Computer Engineering Project, committee 5CC, semester 261): an FPGA
accelerator for the sentence-embedding model `paraphrase-multilingual-MiniLM-L12-v2` (12 BERT
encoder layers, hidden size 384, sequence length up to 128) on the Kria KV260
(`xck26-sfvc784-2LV-c`, target clock 200 MHz), used for RAG scoring.

The PS (ARM Cortex-A53) runs the model and sends every matrix product to the PL as a **GEMM
job** over AXI4-Stream (through a Xilinx `axi_dma`), configured over AXI4-Lite. In this phase the
PS software is a bare-metal C program (the runner in `sw/`) loaded over JTAG, which is what
requirement Q7 asks for; PYNQ is not a requirement of this phase (`docs/decisions/0010-q7-bare-metal-pynq-open.md`);
in phase 2 no platform is fixed: PYNQ on Kria Ubuntu is planned for the application, the runner
is kept for measurements (`docs/decisions/0014-phase2-software-on-pynq.md`). The PL computes
`C = rescale(A × B) + bias` in INT8 with Q.16 outputs; LayerNorm, softmax, GELU and quantization
stay in software for the MVP (moving them to the PL is a stretch goal).

The work has four layers, and they must stay consistent with each other:

| Layer | Location | Role |
| --- | --- | --- |
| Golden model | `model/golden/` | Bit-exact integer simulation of the FPGA datapath. RTL must match it. `gemm_job.py` is the reference for one GEMM job. |
| RTL | `hw/rtl/` | SystemVerilog implementation of the PL core (`tpu_top`). |
| Hardware specification | `docs/hw/` (Markdown) | System docs (interface, architecture and stream format, register map, programming model, verification plan, open issues) and one spec per block: interface, operation, requirement tables, results. |
| Float baseline | `model/float_ref/`, `model/main.py` | Float32 reference and NumPy-vs-PyTorch report (`model/report.md`). |

`docs/report/` is the capstone report (see Documents). `docs/decisions/` records the team's
decisions and `docs/howto/` the procedures to redo (see Rules). `docs/guide/` explains the integer
arithmetic in Vietnamese. `docs/research/` holds the literature survey and the paper's data log
(see Rules). `results/` holds the raw output of measurement runs, one `<date>-<topic>/` folder
per run. `docs/hw/00 - Hardware Index.md` is the entry point of the hardware specs and the module status table.

`model/model_quant/` is a separate, earlier-stage CPU study of a different scheme (static per-tensor
W8A16, Q30 requantization, calibration-based). It is not the golden model for the RTL, so do not
take bit widths or formats from it. It is being moved there from `sw/` and is not tracked in git
(it stays only on the maintainer's machine, with its own `model/pyproject.toml` and `uv.lock`); its
scripts and README still use `sw/model_quant` paths. The PS software is in `sw/` (see
`sw/README.md`).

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
- Commit the `run_info.txt` the run writes next to the reports (OS, CPU, threads, Vivado,
  commit), and say which machine and OS the numbers come from: post-route slack and LUT counts
  differ between machines for the same netlist (`docs/decisions/0007-record-synth-run-machine.md`).
- Do not commit Vivado logs (`hw/synth/build/`, `hw/bd/build_logs/`, `vivado*.log`): they hold
  the host name and the user's paths, and both folders are ignored. Read the log after every
  run instead (this applies to `hw/bd/build_system.tcl` too), and write down from it in the
  reply, and in the spec or `docs/hw/00 - Hardware Index.md` when the numbers are recorded:
  who ran it, on which machine and OS, when, at which commit, whether it finished (any `ERROR`
  or `CRITICAL WARNING`, failed runs included), and the timing and resources it gave.
- Committed `.rpt` files show `<repo>` instead of the local path of the checkout; the host name
  stays. `write_run_info` does it for both scripts (decision 0008), and the pre-commit hook does
  it for every file (see Commits and pull requests).
- If the run could not be done, say why and do not claim that timing is met.
- This is a timing check for the target FPGA, not a test on the board.

**Exception: comment-only changes** (team decision, 2026-12-12). A change that touches only
comments in `hw/rtl/` needs no new post-route run, because the netlist cannot change. Show
instead that `git diff -U0 hw/rtl` contains no changed line that is not a comment, and that the
RTL still compiles and elaborates (`xvlog -sv` on the files of `rtl.f`, then `xelab tpu_top`).
The QuestaSim 10.2c on the maintainer's Windows machine rejects size casts such as `WIDTH'(x)`
in the existing RTL, so it cannot serve as this check. Any change to code, even one character
outside a comment, falls under the rule above.

### Official RTL only

Only files listed in `hw/rtl/rtl.f` are official RTL. Reference or study code (for example earlier
`*_q16.sv` experiments) must never be added to `rtl.f`, synthesized or implemented. New official
modules are verified, synthesized and reported as above.

### Commits and pull requests

The repo owner (the configured git user) is the only author. Do not add `Co-Authored-By` or any
AI attribution line (such as "Generated with Claude Code") to commit messages or PR descriptions.
Commit or push only when asked.

The pre-commit hook in `.githooks/` replaces this machine's paths in every staged text file: the
checkout becomes `<repo>`, the home folder `~` (host names are kept;
`docs/decisions/0009-hide-local-paths-on-commit.md`). `make` enables it on its first run in a
clone; without make, run `git config core.hooksPath .githooks` once. Check that
`git config core.hooksPath` prints `.githooks` before committing, and never bypass the hook with
`--no-verify`.

### Write down what others must be able to redo

Other members run their own agents, which see only the repository: not this chat, not personal
memory (`~/.claude/`), not `CLAUDE.local.md`, not the ignored `docs/TODO.md`. When a piece of
work is important, record it in a tracked Markdown file in the same commit:

- A **decision** (a design, interface, format, tool or team-rule choice, or anything someone
  might later ask "why?" about) goes in `docs/decisions/NNNN-<topic>.md`, NNNN being the next
  free four-digit number: date, context, decision, reasons, consequences, affected files.
  Template and index: `docs/decisions/README.md`. A replaced decision gets a new record; the old
  one is marked `Superseded by NNNN`, never rewritten.
- A **procedure** that took effort to get right (board bring-up, block design, tool setup,
  workarounds) goes in `docs/howto/<topic>.md`: tool versions, exact commands, expected output,
  problems met and their fixes. Template and index: `docs/howto/README.md`.
- Hardware specs stay in `docs/hw/`, report decisions in `docs/report/guidelines/`; link to them
  instead of copying. A standing rule for agents also goes in this file.

Write so that an agent with no prior context can redo the work from the file alone. Update the
index of the folder in the same commit. Never put passwords, keys, tokens or personal data in
these files. Say in the reply which file was written.

### Research data and novelty claims

The team plans to develop the project into a paper (`docs/decisions/0005-aim-for-publication.md`).
The literature survey is `docs/research/related-work.md`.

- Never write that something is first, novel or not done before unless the survey supports it,
  and then only in the survey's own terms ("in our survey of OpenAlex up to YYYY-MM-DD", with
  the survey's date). The survey read abstracts only: check the closest works in full text
  before such a claim goes into a paper. Cite only works verified to exist, and only for what they contain.
- A measurement that may be used in the paper is logged in `docs/research/data-log.md` in the
  same commit as its raw output: date, commit, build, board, command, raw output path. A number
  that cannot be reproduced from its entry is not used.
- Raw output goes in `results/<date>-<topic>/` with a README (machine, commit, build,
  commands), never under `docs/`. Measurement scripts live in `sw/host/` (`sweep.py`,
  `bench.py`); `sw/host/plot_results.py` turns `results/` into the chart data of the report.
  Measure baselines on an idle machine: no build or simulation running at the same time.
- When choosing between tasks, say which paper evidence each one produces.
- `docs/research/` already holds the survey, `screened-papers.csv` and `scripts/`: read a file
  there before writing to it, never overwrite it.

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
make lint-c / make format-c                  # clang-format + clang-tidy of sw/ (sw/.clang-*)
make lint-py / make format-py                # Ruff check + format of the Python (ruff.toml)
hw/sim/xsim_wave.sh <test> [--batch]         # Vivado xsim instead of QuestaSim
bash hw/sim/xsim_regress.sh "$(pwd)" <report> # whole regress.list on Vivado xsim (ONLY=<regex>)
COV=1 bash hw/sim/xsim_regress.sh "$(pwd)" <report>  # same, with code coverage (xcrg HTML report)
python hw/sim/xsim_cov_summary.py hw/sim/xsim/cov_reports/snap_default/codeCoverageReport  # per module, CSV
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
- Record results in the block's spec in `docs/hw/` and in `docs/hw/00 - Hardware Index.md`.

### Python

```bash
# model/ (golden model + float baseline): requires pretrained/paraphrase-multilingual-MiniLM-L12-v2/
#   (Hugging Face download, not tracked; paths in model/golden/config.py)
uv venv model/.venv --python 3.12
uv pip install --python model/.venv -r model/requirements.txt
python model/main.py                 # interactive prompts; writes model/report.md
python model/golden/main.py           # golden model only, prints a trace
python -m model.golden.check_gemm_job # GEMM job reference checks (run as a module)
```

`model/requirements.txt` pins `transformers` 5.x. `model/pyproject.toml` / `uv.lock` belong to the
`model_quant` study and need `transformers` <5, so the two dependency sets conflict; keep them in
separate environments. Scripts never download weights: the pre-trained models downloaded from Hugging Face are in
`pretrained/` (untracked, kept unmodified), and `model/golden/config.py` holds their paths.

### Documents (LaTeX, pdfLaTeX + BibTeX)

```bash
make report     # docs/report/HK261-DAGD1-579.pdf   (= cd docs/report && latexmk): one-sided, the PDF to submit
make report-print  # docs/report/HK261-DAGD1-579-print.pdf: two-sided book, for printing on paper
chktex -q -l .chktexrc main.tex   # lint, from docs/report
```

Auxiliary files go to `docs/report/build/`; settings are in `docs/report/latexmkrc`.

### Cleanup

```bash
make clean            # sim (hw/sim), synth (hw/synth/build, .Xil, vivado*.jou/log), Python caches
make clean-docs       # LaTeX build/ and stray aux files in docs/report, keeps the PDF
make clean-docs-all   # also the PDFs and SyncTeX files
make distclean        # all of the above
```

None of them touches tracked files, `hw/synth/reports/`, `temp/`, virtual environments or weights.
Do not use `git clean -X` at the root: it would delete `.venv/`, `pretrained/` and
the maintainer's ignored notes in `docs/`.

### Stale material to ignore

- `model/golden/README.md` mentions `model.test_numpy_model` and `docs/integer_arithmetic.md`, which
  are not in the repo. The arithmetic write-up lives in `docs/guide/`.
- The LaTeX design specification `docs/draft/` was removed; its content now lives in `docs/hw/`
  and its last version is in commit `95bce58`.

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

### Golden model (`model/golden/`)

`hwtypes/` provides `Fixed` and `Scale`: every runtime value carries a declared width and follows
HDL width-growth rules, and `.resize(bits, name=...)` is the equivalent of declaring a register
(raises on overflow by default). Bare `int64` arithmetic in the runtime path defeats this check.
`model/golden/README.md` maps each layer to its formulas, registers, LUTs and widths.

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
- Each block's requirement table (R1, R2, ...) is in its spec in `docs/hw/`; the tests check these
  IDs. When a block's behavior changes, update its table. A new system-level or block spec is
  written in Markdown in `docs/hw/`.

### Memory constraint

The word-embedding table (about 96 MB as INT8) and the 12 layers of weights (about 21 MB) do not fit
on-chip and must be read from DDR. Designs should assume this.

## Documents

### Capstone report (`docs/report/`)

Before writing or editing it, read `docs/report/CLAUDE.md` and the guidelines it lists in
`docs/report/guidelines/` (integrity, appearance, style, structure, LaTeX, checklist, figures). They record
the team's decisions on layout, font, cover, header, footer, front matter and writing style; a new
standing decision from the team goes into those files in the same change.

The report is about the accelerator (`docs/decisions/0011-report-focus-on-accelerator.md`). The
PS software, the RAG demo, the host tools and the CPU/GPU comparisons are still reported, but
briefly; charts are common types only (bar, line, scatter) and never repeat a table.

### Integrity (report and specs)

Numbers come only from the repo: `hw/synth/reports/` for timing and resources, `model/report.md`
for accuracy, `model/golden/` for formats and widths. Cite only sources that have been verified to
exist, and only for what they contain. Never invent facts about people (acknowledgements, lenders,
committee); leave a `\note{}` instead.
