# 04. Report structure and content sources

The report has 7 chapters, one file each in `sections/`, and 2 appendices in `appendix/`. Most
content comes from the Markdown specs in `docs/hw/`, but is **rewritten in a report voice**, not
copied verbatim. Chapters 1–7 were first ported from the old LaTeX design specification
(`docs/draft/`, removed, last version in commit `95bce58`); the column "Source" gives the current
source.

## Outline and sources

| Chapter (file) | Content | Source |
| --- | --- | --- |
| 1 Introduction (`01-introduction.tex`) | Motivation (embeddings for RAG on an edge FPGA), Problem Statement, Objectives and Scope, Contributions, Report Structure | The current report (requirements Q1–Q9, scope). Contributions: written fresh, listing only what has been completed. |
| 2 Background (`02-background.tex`) | Sentence embeddings and RAG, the BERT/MiniLM encoder architecture, integer quantization, systolic arrays, the KV260 platform | `docs/guide/`, `docs/hw/02 - Architecture.md`. Needs new writing, because the draft assumed the reader already knew this. |
| 3 Related Work (`03-related-work.tex`) | Transformer accelerators on FPGA, transformer quantization, summary and positioning of the project | The Related Work section and table `tab:related` of the draft's chapter 1, `bib/references.bib` |
| 4 System Design (`04-system-design.tex`) | System overview, HW/SW partitioning, number representation, datapath architecture, memory organization | `docs/hw/01 - Interface.md`, `docs/hw/02 - Architecture.md` |
| 5 Implementation (`05-implementation.tex`) | Golden model, RTL modules, software | Each block's spec in `docs/hw/`, `docs/hw/04 - Programming Model.md`, `model/golden/README.md` |
| 6 Verification and Evaluation (`06-evaluation.tex`) | Verification method, accuracy, timing and resources, performance, discussion | `docs/hw/05 - Verification Plan.md`, `model/report.md`, `hw/synth/reports/` |
| 7 Conclusion (`07-conclusion.tex`) | Summary, limitations, future work | Written fresh. `docs/hw/06 - Open Issues.md` is the source for Limitations and Future Work. |
| Appendix A Register Map (`appendix/a-register-map.tex`) | Register table and fields | `docs/hw/03 - Register Map.md` |
| Appendix B Test Plan (`appendix/b-test-plan.tex`) | All tests T01–T19, requirements checked, status | `docs/hw/05 - Verification Plan.md` |

## Level of detail

- The report presents blocks **in summary**: role, main interface, operation, results. The full
  requirement tables R1, R2, … are in each block's spec in `docs/hw/`. The report refers to them,
  or puts them in an appendix if the team asks.
- Each block should have at least one figure (a TikZ figure in `figures/`, or a figure of the old
  draft from commit `95bce58`) and one sentence giving its measured result (timing, resources)
  with its source.
- Do not repeat content in two chapters. Chapter 4 says *what the design is and why*, chapter 5
  *how it is implemented*, chapter 6 *what was measured*.

## Adding a chapter or section

- Add `\include{sections/<file>}` to `main.tex` after `\mainmatter`.
- Labels follow the pattern in `05-latex.md`.
- Update the outline table in this file if the structure changes.
