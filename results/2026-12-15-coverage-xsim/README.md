# Code coverage of the block regression, Vivado xsim, 2026-12-15

The whole `hw/sim/regress.list` (149 runs) was run again with code coverage, then the coverage of
each block was read in the configuration it has inside the TPU top. **All 149 runs pass**, with
no `[SVA]` message.

| Coverage of the 14 RTL modules, as configured in the TPU top | Covered / total | % |
| --- | --- | --- |
| Statements | 781 / 785 | 99.5 |
| Branches | 316 / 319 | 99.1 |
| Conditions | 236 / 242 | 97.5 |

## Setup

- **Machine:** laptop, Intel Core i7-10750H, Windows 11 Pro (build 26300), Git Bash.
- **Simulator:** Vivado Simulator 2025.1, code coverage `-cc_type sbct` (statement, branch,
  condition, toggle) at elaboration; reports by `xcrg` 2025.1.
- **Commit:** `58f2ba2` (branch `dev`), RTL and testbenches as committed; the coverage option of
  `hw/sim/xsim_regress.sh` and `hw/sim/xsim_cov_summary.py` are committed together with this
  folder.
- **Date:** 2026-12-15, compile at 21:31:36 (UTC+7), last run at 22:07:53.

## Commands

From the repo root, in Git Bash:

```bash
COV=1 bash hw/sim/xsim_regress.sh "$(pwd)" regress_cov.rpt
for s in $(ls hw/sim/xsim/cov_reports); do
  python hw/sim/xsim_cov_summary.py hw/sim/xsim/cov_reports/$s/codeCoverageReport \
    > results/2026-12-15-coverage-xsim/per_snapshot/$s.csv
done
```

Each parameter set of the list is elaborated once (a *snapshot*), and every run of that snapshot
adds to its coverage database. `xcrg` 2025.1 crashes (segmentation fault) when it merges the
databases of two snapshots with different parameters, even two of them, so the script writes one
report per snapshot. In this run the first version of the script still tried the merge, which
failed; the per-snapshot reports were then made by hand with the command the script now runs
(`xcrg -cov_db_dir cov -cov_db_name <snapshot> -report_dir cov_reports/<snapshot>
-report_format html`). The HTML reports are not committed (they copy the source files and this
machine's paths); the CSV files are.

## How the table above was built

`coverage_design.csv` takes, for every RTL module, the variant that the TPU top instantiates, from
the snapshot `snap_default`. That snapshot runs every test without a parameter override, which
includes the tests of the PE, rescale, GEMM Tile, buffers, loader, packer, controller, registers
and TPU top, and the real instances of all blocks inside the GEMM Tile and the TPU top. A module
counts every instance of that variant in the testbench (for example the PE inside four arrays).

- `systolic_array` has no statement, branch or condition of its own: it only instantiates and
  connects the PEs, whose coverage is the `pe` line.
- `tpu_top` has one statement and no branch or condition: it only connects the blocks.

## What is not covered

Every uncovered item was read in the reports:

- **Parameter checks**, constant for the design's parameters: the `$fatal` guard and the
  `DATA_WIDTH`/`DEPTH` conditions of `sync_fifo`, `(N % 4) != 0` and its `$fatal` in
  `out_packer`, `FLUSH == 0` in `gemm_tile`.
- **Default branch of a state machine** in `gemm_loader`, unreachable.
- **One guard of `gemm_ctrl`** (`!rel_pending` never false where it is tested): one of the
  redundant conditions that the injected-bug study already found the stream order to guarantee.
- **One condition of the Rescale Unit in the GEMM Tile** (accumulator outside 26 bits): real tiles
  never reach it; the Rescale Unit's own tests, in their configuration (`TAG_WIDTH=8`), cover all
  18 conditions.

## Toggle coverage is not used

xsim also recorded toggle coverage, but its data are incomplete: it reports no toggle for the
modules with many instances (PE, Rescale Unit), and 0 for registers that the tests visibly change
(for example the tile counters of `gemm_ctrl` and `gemm_loader`). The toggle columns stay in the
CSV files but are not quoted in the report.

## Files

| File | Content |
| --- | --- |
| `regress_cov.rpt` | One line per run, as `hw/sim/xsim_regress.sh` writes it |
| `coverage_design.csv` | The 14 RTL modules as configured in the TPU top, with the total |
| `per_snapshot/<snapshot>.csv` | Every module variant of every snapshot (`hw/sim/xsim_cov_summary.py`) |
