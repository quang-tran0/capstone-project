# 02. Appearance

The team has settled the decisions below. Do not change them on your own. To change one, ask the
team first, then update this file in the same change. Each entry says where it is implemented, so
that another agent can redo it.

Reference for appearance: `docs/sample-report/12202025_updated.pdf` (font, font size, line
spacing, header). Reference for the cover and committee: the other Capstone reports in
`docs/sample-report/`.

## Page and font

| Decision | Value | Implemented in |
| --- | --- | --- |
| Paper size | A4 | `main.tex`: `\documentclass[a4paper,...]` |
| One-sided or two-sided | Two versions from the same source. **Submission version** `HK261-DAGD1-579.pdf` (`latexmk`, `make report`): `oneside, openany`, no blank pages, because the team submits a PDF (decision of 2026-12-12). **Print version** `HK261-DAGD1-579-print.pdf` (`make report-print`): `twoside, openright`, chapters open on a right-hand (odd) page, blank pages before chapters accepted, for two-sided printing. | `main.tex` chooses by job name; `latexmkrc` (`REPORT_PRINT=1`) |
| PDF file name | `HK261-DAGD1-579.pdf` (submission) and `HK261-DAGD1-579-print.pdf` (print): semester code, project code, group number, as the faculty named earlier years' reports (team decision of 2026-12-12) | `latexmkrc` (`$name`) and `\ReportPrintJob` in `main.tex`: change both together |
| Body font size | 12pt | `main.tex`: option `12pt` |
| Font | Vietnamese Computer Modern from `vntex` (`vnr`, `vnss`, `vntt`), as in the sample `12202025_updated.pdf`. Not Latin Modern, Times or any other font. | `main.tex`: `font=cm`, handled in `preamble/report.sty` section 1 |
| Line spacing | 1.5 (`\onehalfspacing`) in the body. Footnotes, floats and captions stay single-spaced. | `main.tex`: `spacing=onehalf`, `report.sty` (package `setspace`) |
| Paragraphs | No indent, separated by a blank space (`parskip`). Never end a paragraph with `\\`. | `report.sty` section 2 |
| Page bottom | `\raggedbottom`: a page stops where the text ends, without stretching the space between paragraphs to fill it (the two-sided print version defaults to `\flushbottom`, which leaves large gaps when an `[H]` figure is pushed to the next page) | `preamble/packages.tex` |
| Margins | Left/right 2.5 cm, top 3.5 cm, bottom 2.5 cm | `report.sty` section 2 (`geometry`) |
| Chapter tabs | Black box with the chapter number on the outer page edge (`thumbs`) | `main.tex`: option `thumbs` |
| Chapter titles | Large chapter number, right-aligned; chapter name in bold capitals, slightly letter-spaced | `report.sty` (`\titleformat{\chapter}`) |
| Numbering | Down to `\subsubsection` (1.2.3). Figures, tables and equations numbered per chapter (Figure 4.2). | `report.sty` sections 3–4 |
| Interface language | English (`english`, the default) | `main.tex` |

## Cover (style `classic`)

Implemented in `preamble/covers/classic.tex`, data in `preamble/metadata.tex`. From top to
bottom:

1. `VIETNAM NATIONAL UNIVERSITY HO CHI MINH CITY`, `HO CHI MINH CITY UNIVERSITY OF TECHNOLOGY`,
   `Faculty of Computer Science and Engineering`, centered.
2. BK logo.
3. `COMPUTER ENGINEERING PROJECT` (the official English course name, `\course`), then the title
   between two rules. The title uses a fixed size of 17.28pt, independent of the body font size,
   so that it does not overflow the margins at 12pt. The title block is centered on the page even
   when it is wider than the text area.
4. `MAJOR: COMPUTER ENGINEERING` and `COMMITTEE: 5CC COMPUTER ENGINEERING PROJECT`, centered. The
   committee is written as code + name, as in the sample reports ("2CC COMPUTER ENGINEERING",
   "4CC COMPUTER ENGINEERING PROJECT").
5. Information block centered, labels right-aligned:
   - `Supervisor:` Assoc. Prof. Dr. Phạm Quốc Cường
   - `Committee Members:` one per line, role in parentheses in a third column:
     Assoc. Prof. Dr. Trần Ngọc Thịnh (Chair), B.Sc. Nguyễn Thành Lộc (Secretary),
     M.Sc. Phạm Kiều Nhật Anh (Member)
   - `Reviewer:` shown only once a reviewer has been assigned (`\addreviewer`)
   - `Authors:` full names with Vietnamese diacritics and student IDs of the 3 members
6. `Ho Chi Minh City, <month year>` at the bottom of the page, **taken from the build month** (no
   fixed `\date`). The team submits in December 2026.

Name conventions: every Vietnamese name, of lecturers, committee members and students alike, is
written in full **with its diacritics**: writing a name correctly is a matter of respect (team
decision of 2026-12-17, replacing the earlier rule that wrote lecturers and committee members
without diacritics). Titles are in English (PGS. TS. → Assoc. Prof. Dr.; ThS. → M.Sc.; CN. →
B.Sc.). No email addresses on the cover.

In the Acknowledgement, too, the names of the people thanked keep their **diacritics** (team
decision of 2026-12-14). The laboratory
has no name; it is called only "the laboratory", without its room number.
The names are written alone, without Mr./Ms. or a degree (team decision of 2026-12-19).

Committee information: Committee 5CC, Computer Engineering Project, defense at 07:30 on
2027-01-05 at campus CS1, 5 projects.

## Header

Implemented in `preamble/headers/classic.tex`.

- BK logo 11 mm high (enlarged from 9 mm, 2026-12-12), then two lines
  `University of Technology, Ho Chi Minh City` and `Faculty of Computer Science and Engineering`.
- Text in **bold, normal (roman) font**, as in the sample `12202025_updated.pdf`. No typewriter
  font (`\ttfamily`).
- No chapter or section name in the header.
- A thin 0.3pt rule under the header.
- Submission version (one-sided): every page like an odd page. Print version (two-sided): even
  pages mirror odd pages, the logo always on the outer edge.
- `headheight` is computed from the font size (3 × font size) to avoid the fancyhdr warning.

## Footer

Implemented in `preamble/headers/classic.tex`, text in `\footertext` in `metadata.tex`.

- Inner side (left; on even pages of the two-sided print version, right):
  `Computer Engineering Project Report • Semester 1, 2026–2027`.
- Outer side: page number. Front matter uses `Page iii` (Roman numerals, no total), the main part
  uses `Page x/y` (y = total number of pages).
- `\footnotesize`, normal font. A thin 0.3pt rule above the footer.
- **No** wording such as "Assignment for ...", and no all-capitals text. This is a capstone
  project, not a course assignment.
- The team is in the English-taught program: every word on the cover, header and footer is in
  English.

## Front matter and document order

Implemented in `main.tex` and `frontmatter/`. Settled order:

1. Cover (not numbered)
2. Declaration: `\chapter*{Declaration}`, listed in the table of contents. One paragraph of
   declaration; at the bottom, place, date and "The authors" with the 3 members' names. **No**
   signature table, box or student IDs.
3. Acknowledgement
4. Abstract: ends with one `Keywords:` line (4–6 keywords)
5. Table of Contents
6. List of Figures, List of Tables (option `lists`), with no extra gap between the entries of
   two chapters (team decision of 2026-12-20: the gaps pushed the last figure of the List of
   Figures alone onto a new page; implemented in `\printfrontlists`, `report.sty`). Long captions
   get a short form (`\caption[short]{long}`) so that each entry fits on one line.
7. List of Abbreviations (package `acro`, layout `longtable`, shows only terms used with `\ac`). No
   separate abbreviation table inside chapters. **Two columns** only: abbreviation and full form,
   in alphabetical order. **No row-number column** (team decision of 2026-12-12). Reason: readers
   look terms up alphabetically; a row number carries no information and changes every time a
   term is added or removed.
8. Chapters (Arabic numerals, starting from `Page 1`)
9. References (`IEEEtran`, titled "References")
10. Appendices

Page numbering: `\frontmatter` (Roman i, ii, …) before the cover, `\mainmatter` (Arabic) right
before the first chapter. Never number pages by hand.

There is no **Members & Workload** page (the team removed it). Do not add a member or workload
table back into the front matter.

## Tables, figures, captions

- Table captions go **above** the table, figure captions **below** the figure. The labels "Table
  1.2:" / "Figure 1.2:" are bold (`caption`, `labelfont=bf`).
- Tables use `booktabs` rules (`\toprule`, `\midrule`, `\bottomrule`), no vertical rules.
- Two kinds of table body (team decision of 2026-12-20; macros in `preamble/packages.tex`):
  - **Tier A**, every row on one line (numeric and parameter tables, the generated
    `\inputtable` tables): `\tablestriped` in the float before the tabular and `\stripestart`
    right after the header `\midrule`. Body rows alternate white and light grey, the first body
    row white, the header white. These tables keep their outer column padding (no `@{}` at the
    edges), so the grey band ends exactly where the rules end.
  - **Tier B**, cells that wrap onto several lines: white body, `\rowrule` (thin, 18 % black)
    between two entries, never after the header `\midrule`, before `\bottomrule` or inside an
    entry of several rows (a row whose first cell is empty belongs to the entry above). A long
    table may tighten it in its float with `\setlength{\rowrulesep}{2pt}` (Table 8.3 does, to
    stay on one page, and Table B.1, to stay on two).
    The test-plan `longtable` of Appendix B is Tier B too. Wrapped text is set ragged right
    (column types `L` and `P{..}` of `report.sty`, not `X` and `p{..}`): justified narrow
    columns stretch the spaces between words.
  - Never `tabular*` with `\extracolsep` in Tier A: the stretched gaps are not shaded, so the
    bands break. Use `tabularx` with an `X` column.
  - Every table is set in `\small` and has a header row in bold (math too, `\boldsymbol`) with a
    `\midrule` below it. A total row (after a `\midrule`) is bold. The jobs are named QKV, Score, Context, Attention
    output, FFN1 and FFN2 in every table (team decision of 2026-12-20).
  - A table that uses neither keeps the plain booktabs look: every table of `zz-vi/` until it is
    synced.
- Figures are drawn in TikZ following [07-figures.md](07-figures.md).

## Emphasis blocks

- The research question (Problem Statement, chapter 1) is in a `quote`, in italics (`\emph`). No
  box.
- **No boxes with a colored background or border (`tcolorbox`, `keybox`, `mdframed`) in the
  body.** Reason: reports and scientific papers almost never use colored boxes, so they look like
  a textbook or slides. Colored boxes also print badly in black and white, and are hard to use
  consistently when there are only a few blocks. The `keybox` environment still exists in
  `report.sty`, but the report does not use it (team decision of 2026-12-12).
- To stress a point, use a sentence, `\paragraph{...}`, or `\term{...}` for a new term.
