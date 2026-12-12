# 0001. Hardware specs in Markdown in `docs/hw/`; LaTeX draft removed

- Date: 2026-12-12
- Status: Accepted
- Decided by: the team

## Context

The design specification was a LaTeX document in `docs/draft/` (about 94 pages): interface,
architecture, one section per block with its requirement table, register map, programming
model, verification plan, implementation results. Its content had been ported into the capstone
report (`docs/report/`), and keeping a second LaTeX document up to date had become a burden.
`CLAUDE.md` also required writing a block's spec section before its RTL.

## Decision

- `docs/draft/` is removed. Its last version is in commit `95bce58`.
- Hardware specs are Markdown files in `docs/hw/`, entry point `docs/hw/00 - Hardware Index.md`:
  six system documents (`01 - Interface` to `06 - Open Issues`) and one file per block, each
  with its requirement table (R1, SK1, GT1, ...) that the tests check by ID.
- Any new system or block spec is written in Markdown in `docs/hw/`, never as LaTeX.
- The rule "write the spec before the code" is dropped. When a block's behavior changes, its
  requirement table in `docs/hw/` is updated.

## Reasons

- Only the report needs LaTeX; Markdown specs are read directly on GitHub and in the editor.
- The RTL headers, the testcases and the report's test-plan appendix refer to requirement IDs,
  so the requirement tables had to survive the removal.

## Consequences

- Figures and waveforms of the draft were not ported. Their TikZ sources are in commit `95bce58`
  (`docs/draft/figures/`); copy one from there if the report needs it.
- The figure rules moved to `docs/report/guidelines/07-figures.md`, and the figure render tool
  to `docs/report/tools/render_figures.sh`.
- `make draft` no longer exists; `make docs` builds only the report.
- The `Spec:` header comments of the RTL and the testcases point to `docs/hw/` (see 0002 for how
  the RTL comments were changed without a new synthesis run).

## Affected files

- `docs/hw/*.md`
- `CLAUDE.md`, `Makefile`
- `docs/report/CLAUDE.md`, `docs/report/guidelines/*`
- `hw/rtl/**/*.sv`, `hw/testcases/*/*_common.sv` (header comments only)
- `model/numpy/gemm_job.py`, `sw/host/tpu_stream.py` (docstrings)
