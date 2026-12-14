# Guide for agents writing and editing the report

Applies to every change in `docs/report/`: chapter content, front matter, template
(`preamble/`), figures, references. The report is the team's Capstone Project report, written in
English and built with pdfLaTeX + BibTeX.

## Read before you start

Read in this order. Each file is short, and every rule in it is a decision the team has made:

1. [guidelines/01-integrity.md](guidelines/01-integrity.md): sources of numbers, citations, what
   must never be invented. **Required for every task.**
2. [guidelines/02-appearance.md](guidelines/02-appearance.md): page layout, font, cover, header,
   footer, front matter, page numbering. Read when touching `main.tex`, `preamble/`,
   `frontmatter/`.
3. [guidelines/03-writing-style.md](guidelines/03-writing-style.md): writing style and how text,
   tables and figures are presented. Read when writing or editing text.
4. [guidelines/04-structure.md](guidelines/04-structure.md): chapter outline, and where content
   comes from (`docs/hw/`, `model/`, `hw/synth/reports/`).
5. [guidelines/05-latex.md](guidelines/05-latex.md): which file holds what, macros, labels,
   figures, abbreviations, references.
6. [guidelines/06-checklist.md](guidelines/06-checklist.md): build, checks, reporting the result.
   **Run it before saying the work is done.**
7. [guidelines/07-figures.md](guidelines/07-figures.md): rules for TikZ figures and how to render
   each figure for checking (`tools/render_figures.sh`). Read when drawing or changing a figure.

## Golden rules

- The report is about the accelerator (`docs/decisions/0011-report-focus-on-accelerator.md`):
  everything else is reported, but briefly, and charts are only common types (bar, line,
  scatter) that do not repeat a table. Details in `guidelines/04-structure.md` and
  `guidelines/07-figures.md`.
- Never invent numbers, facts, citations or details about real people. When information is
  missing, leave `\todo{...}` or `\note{...}` and tell the person who asked.
- Do not change the presentation decisions in `02-appearance.md` on your own. Ask first. When the
  team decides otherwise, update that file in the same change.
- When a request is unclear, ask; do not guess.
- Do not commit or push unless asked. Commits carry only the repo owner's name, with no
  `Co-Authored-By` or any AI attribution line (see `CLAUDE.md` at the repo root).

## When the team makes a new request

A request meant to last ("from now on the header must...", "never write...") goes into the
matching guideline file in the same change, with a short reason if there is one. Later agents
will not know what was said only in chat.

## Source of technical content

The old LaTeX design specification (`docs/draft/`) was removed; its last version is in commit
`95bce58`. The specs of the system and of each block are now Markdown in `docs/hw/` (see
`docs/hw/00 - Hardware Index.md`) and are the source of technical content for the report. The
report rewrites them in a report voice; it does not copy them verbatim.
