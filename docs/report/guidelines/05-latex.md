# 05. LaTeX conventions

## Which file holds what

| File | Content | Edit when |
| --- | --- | --- |
| `main.tex` | Class, template options, order of front matter, chapters, references | Changing the document structure |
| `preamble/metadata.tex` | University, faculty, course, semester, title, supervisor, committee, reviewer, members, footer text | Changing cover or footer information |
| `preamble/report.sty` | The whole template: font, margins, headings, captions, header/footer, cover | Rarely. Ask first. |
| `preamble/covers/classic.tex` | Cover layout | Changing the cover layout |
| `preamble/headers/classic.tex` | Header and footer | Changing the header or footer |
| `preamble/abbreviations.tex` | Abbreviations (`\abbreviation{key}{SHORT}{Long form}`) | Using a new abbreviation |
| `preamble/notation.tex` | Math symbols (`\notation{$x$}{Meaning}`) for the List of Symbols | Using a new symbol |
| `frontmatter/*.tex` | Declaration, acknowledgement, abstract, members | Changing the front matter |
| `sections/NN-*.tex` | One chapter per file | Writing content |
| `appendix/*.tex` | Appendices | |
| `bib/references.bib` | References | Adding a citation (see `01-integrity.md`) |
| `figures/` | Images (PNG/PDF) and logos | Adding a figure |

Cover and footer information is edited only in `metadata.tex`, never hard-coded in another file.
In the body use `\thecourse`, `\theinstructor`, … instead of retyping.

## Headings: subsection or paragraph

- A block inside a section becomes a `\subsection` (numbered, listed in the table of contents)
  when it is long (more than about 15 source lines), has its own table or figure, or is
  referenced from elsewhere. A short block of one or two paragraphs keeps a run-in
  `\paragraph{Title.}` (team request, 2026-12-20: long blocks under run-in headings were hard to
  find and follow). Subsection titles use title case and no final period.
- Within one section, use one kind: if any block becomes a subsection, all its blocks do, so that
  a short `\paragraph` does not end up inside the subsection before it. Text before the first
  subsection is the introduction of the section.
- No `\subsubsection` under a section that has no subsections: the next level below a section is
  a subsection.

## Labels and references

- Prefixes: `sec:` (chapter, section), `tab:`, `fig:`, `eq:`, `app:`, `lst:`.
- Refer with `\cref{...}` (adds "Figure", "Table", "Section" by itself). Never type "Figure 3" by
  hand.
- Put the label right after `\caption` or `\chapter`/`\section`.

## Abbreviations

- Declare them in `preamble/abbreviations.tex` and use `\ac{key}` in the text. The first use
  prints the full form, later uses the short form. Plural: `\acp{key}`.
- For the short form only (tables, captions, column heads), write `\acs*{key}` or `\acsp*{key}`,
  always with the star: without it `acro` counts the short form as the first use, and the full
  form is then never printed (team request, 2026-12-19).
- Only terms used with `\ac` appear in the List of Abbreviations: every abbreviation in a table
  needs at least one `\ac` in the text.
- Write the sentence so that it reads well with the full form too: an article before `\ac` must
  fit the full form at its first use ("an \ac{fpga}" printed "an field-programmable gate
  array"), and the full form contains no remark in parentheses.

## Macros for technical names

The macros are in `preamble/macros.tex` (loaded by `main.tex`):

| Macro | For | Example |
| --- | --- | --- |
| `\module{}` | RTL module name | `\module{systolic_array}` |
| `\sig{}` | port, signal | `\sig{step_en}` |
| `\param{}` | RTL parameter | `\param{ROWS}` |
| `\reg{}` | register, register field | `\reg{CTRL.START}` |
| `\file{}` | file name of a public artifact (not a repository path, see `03-writing-style.md`) | `\file{model_quint8_avx2.onnx}` |
| `\hex{}` | hexadecimal number | `\hex{1F}` |
| `\qf{}` | fixed-point format | `\qf{16}` → Q.16 |

## Figures

- Bitmap images go in `figures/`, included with `\includegraphics[width=...\linewidth]{name}`
  (without the file extension).
- TikZ figures are in `figures/*.tex`, use the shared style `preamble/figstyle.tex` and the
  conventions of [07-figures.md](07-figures.md). Render each figure for checking with
  `tools/render_figures.sh`. Figures of the old draft not used yet (waveforms, context figures)
  can be taken back from commit `95bce58` (`docs/draft/figures/`).
- A figure wider than the text area is an error: check the log for `Overfull \hbox`.

## References

- `\cite{key}`. Style `IEEEtran`, numbered in order of appearance.
- The two lines `\bibliographystyle{IEEEtran}` and `\bibliography{bib/references}` in `main.tex`
  are commented out. Uncomment them at the first `\cite`, otherwise BibTeX reports the error "I
  found no \citation commands".
- `\renewcommand{\bibname}{References}` comes before `\bibliography`. Do not add
  `\addcontentsline` for References (the template adds it already).

## Build modes

- `final` (default): the submission version, `\todo`/`\note` hidden.
- `draft`: shows margin notes, a DRAFT watermark and `\listoftodos`. Add `draft` to the options of
  `\usepackage[...]{preamble/report}` to see them, but **the submitted version must be `final`**.

## Pitfalls met

- `titlesec` redefines `\thetitle` as the number of the current heading. To get the document
  title, use `\csname @title\endcsname`.
- Most paths contain a space (`Capstone Project`). Scripts must quote paths.
- pdfLaTeX does not create subfolders of `build/` by itself. `latexmkrc` handles this; do not call
  `pdflatex` directly.
