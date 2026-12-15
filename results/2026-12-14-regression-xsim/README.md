# Block-test regression with Vivado xsim, 2026-12-14

> Superseded by [`2026-12-15-regression-xsim/`](../2026-12-15-regression-xsim/): the failures
> below were testbench problems, fixed there; all 149 runs pass. The script now lives in
> `hw/sim/xsim_regress.sh`.

Run of every entry of `hw/sim/regress.list` with Vivado xsim instead of QuestaSim. The
QuestaSim installed on this machine (10.2c) cannot compile the current RTL (see the repo
`CLAUDE.md`), and `hw/sim/regress.sh` only supports QuestaSim. This run was made during the
committee review of the report, to check what the repo can show about regression.

**This is not a sign-off regression.** 52 of the 149 runs failed, and most of the failures are
simulator crashes (see below). Do not quote "97 of 149" as a result of the design.

## Setup

- **Machine:** laptop, Intel Core i7-10750H, Windows 11 Pro (build 26300), Git Bash.
- **Simulator:** Vivado Simulator 2025.1 (`xvlog`, `xelab -debug typical`, `xsim`).
- **Commit:** `77a0110` (branch `dev`), no uncommitted change in `hw/`.
- **Date:** 2026-12-14, compile at 22:02:58 (UTC+7); end at 22:30:33.

## Command

From the repo root, in Git Bash:

```bash
bash results/2026-12-14-regression-xsim/xsim_regress.sh "$(pwd)" regress_xsim.rpt
```

`xsim_regress.sh` does what `regress.sh` does, with xsim:

- It compiles `rtl.f`, `sva.f` and `hw/tb/testbench.sv` once.
- It elaborates `testbench` and `sva_bind` once per set of parameters from the list. The
  `-generic_top` options go through an option file (`xelab -f`), because `xelab.bat` splits
  arguments at `=`.
- It runs each test with a random seed, through `cmd //c` so that `TESTNAME=...` survives.
- A run passes if the log has `TEST PASSED`, no `TEST FAILED` and no `[SVA]` line. This is the
  rule of `hw/sim/Makefile`.
- The vector tests get the path of their vector file as a plusarg, because xsim runs from
  `hw/sim/xsim/`.

## Results

`regress_xsim.rpt` has one line per run. `failures_excerpt.txt` has the first lines of one
failing log per kind of failure.

| Block | Passed / runs | Failure |
| --- | --- | --- |
| `pe` | 10 / 10 | |
| `sync_fifo` | 19 / 19 | |
| `systolic_array` | 23 / 23 | |
| `rescale_unit` | 9 / 9 | |
| `gemm_tile` | 9 / 9 | |
| `a_buffer` | 6 / 6 | |
| `gemm_loader` | 7 / 7 | |
| `out_packer` | 7 / 7 | |
| `axil_regs` | 6 / 6 | |
| `skew_buffer` | 0 / 16 | xsim kernel crash (`FATAL_ERROR`) in task `skew_cycle` |
| `array_drain` | 0 / 16 | xsim kernel crash in task `drain_cycle` |
| `b_tile_buffer` | 0 / 6 | xsim kernel crash in task `bt_cycle` |
| `gemm_ctrl` | 0 / 9 | output data differ from the testbench model (`ERROR ... expected ...`) |
| `tpu_top` | 1 / 6 | as `gemm_ctrl`; only `top_vector_test` passes |

## What the failures mean, and what they do not

- **Crashes.** The three crashing tasks have the same shape: an `automatic` task with a default
  argument and timing controls (`@(negedge clk)`, `#1`). The crash happens in the first
  cycles, in the testbench process, before any check. It says nothing about the RTL of these
  blocks. The same blocks pass inside larger benches: `gemm_tile` uses `skew_buffer` and
  `array_drain`; `top_vector_test` uses `b_tile_buffer` and checks real MiniLM tiles bit for
  bit against NumPy.
- **Data mismatches in `gemm_ctrl` and `tpu_top`.**
  - The output values differ from the values the testbench model expects. They are close in
    magnitude but not equal.
  - The same tests fail identically on the RTL before commit `439118c`, so that commit did not
    cause them.
  - `top_vector_test` passes on the same snapshot.
  - Whether the cause is the RTL or xsim's handling of the testbench model is **not
    established**. It needs a run of these tests on a QuestaSim version that compiles the RTL,
    or a waveform comparison.
- The PE, FIFO, array, rescale, `gemm_tile`, buffer, loader, packer and register tests pass in
  xsim.

## Not done

- Each test ran with one random seed per entry of the list, as `regress.sh` does. There was no
  repeat with other seeds.
- QuestaSim, which the report and `docs/hw/05 - Verification Plan.md` name as the simulator,
  was not used.
