# 0002. Comment-only RTL changes need no new post-route run

- Date: 2026-12-12
- Status: Accepted
- Decided by: the team

## Context

`CLAUDE.md` requires a Vivado post-place-and-route run (`make synth`) for any added or changed
file in `hw/rtl/`. After `docs/draft/` was removed (0001), eleven RTL files still had the header
comment `Spec: docs/draft, section ...`. Updating them would have meant re-running synthesis for
eleven blocks although the hardware could not change.

## Decision

A change that touches only comments in `hw/rtl/` needs no new post-route run. Instead, show that:

1. `git diff -U0 hw/rtl` contains no changed line that is not a comment;
2. the RTL still compiles and elaborates with Vivado:

   ```bash
   # in a folder holding the files of hw/rtl/rtl.f, in rtl.f order
   xvlog -sv tpu_pkg.sv sync_fifo.sv pe.sv systolic_array.sv skew_buffer.sv array_drain.sv \
     rescale_unit.sv gemm_tile.sv a_buffer.sv b_tile_buffer.sv gemm_loader.sv out_packer.sv \
     axil_regs.sv gemm_ctrl.sv tpu_top.sv
   xelab -debug off tpu_top -s chk
   ```

   Both must end with exit code 0 and no `ERROR`.

Any change to code, even one character outside a comment, still needs the full post-route check.

## Reasons

A comment cannot change the netlist, so the existing reports in `hw/synth/reports/` stay valid.
The compile and elaborate step catches an accidental edit outside a comment.

## Consequences

- QuestaSim 10.2c, installed on the maintainer's Windows machine, cannot be used for this check:
  it rejects size casts such as `WIDTH'(x)`, which the RTL and testcases already use (the
  RTL at commit `95bce58` fails in the same 11 places). `make build` and `make regress` therefore
  fail on that machine; use a newer QuestaSim or Vivado xsim (`hw/sim/xsim_wave.sh`).
- `make lint-rtl` needs Icarus Verilog (`iverilog`), which that machine does not have.

## Affected files

- `CLAUDE.md` (Rules, "Every RTL change")
- `hw/rtl/**/*.sv` (the `Spec:` header comments, updated under this rule on 2026-12-12)
