# 0007. Record the machine and OS of every Vivado run

- Date: 2026-12-13
- Status: Accepted
- Decided by: the team (requested by tienhwng)

## Context

On 2026-12-13 the 12 blocks of `hw/rtl` were synthesized again after a change that only added
`begin`/`end`. The post-synthesis netlists were structurally identical to the previous ones, but
the post-route numbers were not: the previous reports came from Quang's laptop under Arch Linux
(Vivado 2025.1 lin64), the new ones from an i7-10750H laptop under Windows 11 (Vivado 2025.1
win64). Same RTL, same script, same Vivado version, different results:

| Block | WNS Linux → Windows (ns) | Other change |
| --- | --- | --- |
| `tpu_top` | 0.490 → 0.610 | 14,011 → 14,002 LUT, 13,387 → 13,394 FF |
| `gemm_tile` | 0.343 → 0.346 | 12,777 → 12,780 LUT |
| `rescale_unit` | 1.960 → 1.639 | |
| `a_buffer` | 1.625 → 1.283 | |
| `skew_buffer`, `array_drain`, `b_tile_buffer`, `gemm_loader`, `out_packer`, `gemm_ctrl` | within 0.1 ns | |
| complete design (`system`) | 0.240 → 0.465 | 19,024 → 19,023 LUT (different build: the 2026-12-12 bitstream) |

Every run met 200 MHz; DSP, URAM and BRAM counts did not change. Run again on the same Windows
machine (`axil_regs`, 2026-12-13), Vivado gave reports identical to the earlier run except for
the date: on one machine the results repeat, and the spread comes from the change of machine
and OS. Placement and routing are
heuristic and multi-threaded, and AMD only promises identical results for the same Vivado
version, OS, machine and run settings. The Vivado reports name the host and the OS loosely (the
Windows header says "build 9200" for Windows 11) and say nothing about the CPU, the number of
threads or the commit. Vivado's default `general.maxThreads` is 2 on the Windows machine, which
may differ elsewhere.

## Decision

1. Every report folder `hw/synth/reports/<block>/` (and `system/`) holds a `run_info.txt` next
   to the reports: date with time zone, Vivado version and platform, OS and version, CPU model
   and logical CPUs, RAM, `general.maxThreads`, git commit (marked when `hw/rtl`, `hw/synth` or
   `hw/bd` had uncommitted changes) and the command. `hw/synth/run_info.tcl` writes it; it is
   called at the end of `hw/synth/run_ooc.tcl` and of `hw/bd/build_system.tcl`. It is committed
   with the reports. No host or user name is written.
2. A spec, the Hardware Index, the report or the paper that quotes post-route numbers says which
   machine and OS they come from when that matters (comparing runs, or numbers from different
   machines side by side), and never presents a difference between two machines as an effect of
   the design.
3. The `run_info.txt` of the reports that existed before this decision were written by hand from
   the report headers and the git history, and say "not recorded" where nothing is known (CPU,
   RAM and threads of the Linux run of `systolic_array`).

## Reasons

- Slack and LUT counts that move between machines are noise of the tool, not of the design;
  without the conditions of the run, a reader cannot tell the two apart.
- A file next to the reports goes everywhere the reports go, and needs no change to the reports
  themselves (Vivado writes those).
- Not chosen: forcing one "reference machine" for all official numbers. Members work on their
  own laptops (Linux and Windows); recording the conditions keeps every run usable. The team can
  still agree on a reference machine later with a new decision.
- Not chosen: fixing `general.maxThreads` in the scripts. It might reduce the spread, but it is
  not known to make Linux and Windows agree, and it would slow the runs on bigger machines.

## Consequences

- `make synth BLOCK=<block>` and `hw/bd/build_system.tcl` now also write `run_info.txt`; commit it
  with the reports.
- Reports from different machines can be in the repo at the same time (for example
  `systolic_array` from Linux, the other blocks from Windows); `docs/hw/00 - Hardware Index.md`
  says which.
- If the spread between machines matters for a claim (for example a thin margin in the paper),
  run the block on both machines or with several placer directives and report the range.

## Affected files

- `hw/synth/run_info.tcl` (new)
- `hw/synth/run_ooc.tcl`, `hw/bd/build_system.tcl`
- `hw/synth/reports/*/run_info.txt`
- `docs/hw/00 - Hardware Index.md`
- `CLAUDE.md` (rule "Every RTL change: post-route timing and utilization")
