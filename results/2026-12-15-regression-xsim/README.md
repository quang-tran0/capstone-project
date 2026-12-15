# Block-test regression with Vivado xsim, 2026-12-15

Complete run of `hw/sim/regress.list` (149 runs) with Vivado xsim, after the testbench fixes
found while debugging the failures of [`2026-12-14-regression-xsim/`](../2026-12-14-regression-xsim/).
**All 149 runs pass**, with no `[SVA]` message from the AXI protocol checkers. No file of
`hw/rtl/` was changed: the RTL is that of commit `77a0110`.

## Setup

- **Machine:** laptop, Intel Core i7-10750H, Windows 11 Pro (build 26300), Git Bash.
- **Simulator:** Vivado Simulator 2025.1 (`xvlog`, `xelab -debug typical`, `xsim`).
- **Commit:** `77a0110` (branch `dev`) plus the testbench changes of `testbench_fixes.diff`
  (only `hw/testcases/`), committed together with this folder.
- **Date:** 2026-12-15, compile at 20:20:14 (UTC+7), end at 20:53:55.

## Command

From the repo root, in Git Bash:

```bash
bash hw/sim/xsim_regress.sh "$(pwd)" regress_xsim.rpt
```

`hw/sim/xsim_regress.sh` is the script of the 2026-12-14 run moved into `hw/sim/` (Vivado path
in `VIVADO_BIN`). Pass rule as `hw/sim/Makefile`: `TEST PASSED`, no `TEST FAILED`, no `[SVA]`.
Each entry runs with random seeds, as `regress.sh` does; the seeds are in the report.

## Results

| Block | Passed / runs |
| --- | --- |
| `pe` | 10 / 10 |
| `systolic_array` | 23 / 23 |
| `sync_fifo` | 19 / 19 |
| `skew_buffer` | 16 / 16 |
| `array_drain` | 16 / 16 |
| `rescale_unit` | 9 / 9 |
| `gemm_tile` | 9 / 9 |
| `a_buffer` | 6 / 6 |
| `b_tile_buffer` | 6 / 6 |
| `gemm_loader` | 7 / 7 |
| `out_packer` | 7 / 7 |
| `gemm_ctrl` | 9 / 9 |
| `axil_regs` | 6 / 6 |
| `tpu_top` | 6 / 6 |
| **Total** | **149 / 149** |

## What was fixed, and why (all in the testbench, none in the RTL)

1. **`gemm_ctrl` and `tpu_top`: wrong expected values** (`gc_common.sv`). The testbench model
   computed `acc += longint'(a[row][kk]) * longint'(b[kk][col])` on a two-dimensional dynamic
   array of `logic signed [7:0]`. xsim 2025.1 widens such an element to `longint` with wrong
   upper bits: for a job with $K = 4$, `acc` came out near $-3.7 \cdot 10^{18}$ and changed between
   runs. Copying the element into a `logic signed [7:0]` variable before the cast gives the right
   sum, and the expected values then equal the RTL output word for word (for example beat 0 of
   `gc_basic_test`, seed 1: `0004d7c4 0005d8b1 00009fb5 00000db4` from both). The RTL was right.
2. **`skew_buffer`, `array_drain`, `b_tile_buffer`: xsim kernel crash.** The three crashing tasks,
   and only they, passed a conditional expression between string literals
   (`reset_n ? "cycle" : "reset"`) straight to a `string` argument of a task. Assigning it to a
   `string` variable first removes the crash.
3. **`tpu_top`: `[SVA] AXIS1 TVALID dropped before TREADY`** in `top_job_test`
   (`top_common.sv`). The driver `top_run` redrew `tvalid` at random every cycle, so a beat could
   be withdrawn before it was taken, which AXI4-Stream forbids. This is a real testbench bug,
   independent of the simulator; the data were still checked correct (`TEST PASSED`). `top_run`
   now keeps an offered beat until it is taken, as `gc_run` already did.

Fixes 1 and 2 work around xsim; QuestaSim versions able to compile the RTL may not need them, but
the new code is valid for both.

## Files

| File | Content |
| --- | --- |
| `regress_xsim.rpt` | One line per run: status, test, seed, seconds, parameters |
| `testbench_fixes.diff` | The testbench changes this run was made with |
