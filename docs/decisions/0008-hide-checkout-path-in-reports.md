# 0008. Hide the local checkout path in the Vivado reports

- Date: 2026-12-14
- Status: Accepted
- Decided by: the team (requested by tienhwng)

## Context

The Vivado reports in `hw/synth/reports/` are tracked in git (decision 0007 and the post-route
rule of `CLAUDE.md`). Vivado writes a header in every report, and two of its lines describe the
machine:

- `Host`: the host name and the OS (for example `TienHwng running 64-bit ...`);
- `Command`: the report command with the absolute path of the output file, for example
  `-file {C:/Users/<user>/code/HCMUT/Capstone Project/hw/synth/reports/tpu_top/timing_target.rpt}`.

The path names the user's home folder (the Windows account name) and where the checkout lives on
that machine. It tells a reader nothing about the design or the run. On 2026-12-14, 39 of the 42
tracked reports carried such a path. The Vivado logs, which hold many more paths, were already
kept out of git (`hw/synth/build/`, `hw/bd/build_logs/` are ignored).

## Decision

1. The absolute path of the checkout is replaced by `<repo>` in every `.rpt` file that is
   committed. `hide_repo_path` in `hw/synth/run_info.tcl` does it: `write_run_info` calls it on
   the folder of the `run_info.txt` it writes, so every run of `hw/synth/run_ooc.tcl` and
   `hw/bd/build_system.tcl` hides the path in its reports without another step. Both spellings
   (`C:/...` and `C:\...`) are replaced; nothing else in the file changes, line endings included.
2. The host name in the `Host` line is kept: it says which machine produced the numbers, which
   decision 0007 asks for.
3. The 39 tracked reports that carried the path were rewritten once with the same procedure. Only
   their `Command` line changed; every number is unchanged.

## Reasons

- The path is personal (it contains the account name) and is not needed to read or check the
  report; the folder of the report is already given by where it sits in the repo.
- Doing it inside `write_run_info` means no script and no member has to remember it.
- Not chosen: hiding the host name too. The team wants to know whose machine a run came from.
- Not chosen: rewriting the git history to remove the old paths. The repo is shared, and the
  members would all have to clone it again; the old commits keep the paths.

## Consequences

- A report header now reads `-file {<repo>/hw/synth/reports/<block>/timing_target.rpt}`.
- A report written by Vivado outside these two scripts (by hand in the GUI, for example) still
  carries the path: run `hide_repo_path` on its folder, or rerun the script, before committing it.
- Earlier commits still contain the paths.
- This changes one reason given in decision 0007 ("needs no change to the reports themselves"):
  the reports are now changed in this one line. Decision 0007 is otherwise unchanged.

## Affected files

- `hw/synth/run_info.tcl` (`hide_repo_path`, called from `write_run_info`)
- `hw/synth/reports/*/*.rpt` (the `Command` line)
- `CLAUDE.md` (rule "Every RTL change: post-route timing and utilization")
