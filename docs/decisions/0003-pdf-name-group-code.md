# 0003. Report PDF named after the group code `HK261-DAGD1-579`

- Date: 2026-12-12
- Status: Accepted
- Decided by: the team

## Context

`latexmk` wrote `docs/report/report.pdf` and, for the two-sided print build,
`report-print.pdf`. The reports of earlier groups in `docs/sample-report/` are named after the
semester, the course code and the group number (for example `HK251-DAGD1-252.pdf`).

## Decision

- Submission PDF: `docs/report/HK261-DAGD1-579.pdf` (`make report`, or `latexmk` in
  `docs/report/`).
- Print PDF: `docs/report/HK261-DAGD1-579-print.pdf` (`make report-print`).
- `HK261` is semester 1 of 2026-2027, `DAGD1` the code that the faculty's file names use for
  this course, `579` the team's group number.

## Reasons

The file name tells the reader at once which group and semester the report belongs to, as for
the reports of earlier groups.

## Consequences

- The name is set in two places that must stay in step: `my $name` in `docs/report/latexmkrc`,
  and `\ReportPrintJob` in `docs/report/main.tex` (`<name>-print`). `main.tex` picks the
  two-sided layout when the job name equals `\ReportPrintJob`.
- The LaTeX log is `docs/report/build/HK261-DAGD1-579.log`.
- One earlier report also appended the students' IDs to the file name. If the faculty requires
  that at submission, change `$name` and `\ReportPrintJob` and record a new decision.

## Affected files

- `docs/report/latexmkrc`, `docs/report/main.tex`, `docs/report/.gitignore`, `docs/report/Makefile`
- `Makefile`, `CLAUDE.md`
- `docs/report/guidelines/02-appearance.md`, `06-checklist.md`, `07-figures.md`
