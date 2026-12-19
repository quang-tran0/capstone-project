# 04. Report structure and content sources

The report has 8 chapters, one file each in `sections/`, and 2 appendices in `appendix/`. Most
content comes from the Markdown specs in `docs/hw/`, but is **rewritten in a report voice**, not
copied verbatim. Chapters 1–7 were first ported from the old LaTeX design specification
(`docs/draft/`, removed, last version in commit `95bce58`); the column "Source" gives the current
source.

## Outline and sources

| Chapter (file) | Content | Source |
| --- | --- | --- |
| 1 Introduction (`01-introduction.tex`) | Motivation (embeddings for RAG on an edge FPGA), Problem Statement, Objectives and Scope, Contributions, Report Structure. The Problem Statement answers, in this order (supervisor's request, 2026-12-19): what the problem is, what the project solves, how it solves it, and the limits of solving it on the KV260, a low-cost edge board and not a data-centre FPGA card. | The current report (nine named requirements, scope; `docs/decisions/0012-accuracy-target-on-public-benchmarks.md`). Contributions: written fresh, listing only what has been completed. |
| 2 Background (`02-background.tex`) | Sentence embeddings and RAG, the BERT/MiniLM encoder architecture, integer quantization, systolic arrays, the KV260 platform | `docs/guide/`, `docs/hw/02 - Architecture.md`. Needs new writing, because the draft assumed the reader already knew this. |
| 3 Related Work (`03-related-work.tex`) | Integer quantization, recent transformer accelerators on edge FPGAs (table `tab:related`), positioning. Half a page to one page of text plus one table (team request, 2026-12-19); recent works (the last two years) first, because the supervisor asked for up-to-date comparisons. | `docs/research/related-work.md` (section 5: KV260 works read in full), `bib/references.bib`; cite only works read in full |
| 4 System Design (`04-system-design.tex`) | Laid out like the "Overall Architecture" chapter of the CertiGraph report in `docs/sample-report/` (team request, 2026-12-14): system overview with the macro-datapath figure and the design method, HW/SW partitioning with the flow of one sentence, number representation, the GEMM job, PL datapath (tile order, loop nest as an algorithm), memory organization (on-chip buffers, stream format, DDR map), interface between PS and PL (block design, registers, sequence diagram of one job), software stack, performance budget | `docs/hw/01 - Interface.md`, `docs/hw/02 - Architecture.md`, `sw/` (`minilm.c`, `gemm_job.c`, `board.h`, `README.md`) |
| 5 Implementation (`05-implementation.tex`) | Golden model, RTL modules (no per-block timing or resource figures: they are only in the table of chapter 6), software in a few short subsections (team request 2026-12-19) | Each block's spec in `docs/hw/`, `docs/hw/04 - Programming Model.md`, `model/golden/README.md` |
| 6 Verification and Evaluation (`06-evaluation.tex`) | Verification method (totals of code coverage, no per-block table; the test list is the appendix), accuracy, cost of quantization against float32 and PC INT8 software, timing and resources, performance, short CPU/GPU comparison, discussion | `docs/hw/05 - Verification Plan.md`, `model/report.md`, `hw/synth/reports/` |
| 7 Conclusion (`07-conclusion.tex`) | Summary (main results in two paragraphs, not a repeat of the contribution list), limitations | Written fresh. `docs/hw/06 - Open Issues.md` is the source for Limitations. |
| 8 Plan for Phase 2 (`08-phase2-plan.tex`) | Starting point and direction (phase 1 = feasibility on the team's own texts), work already prepared (Operator Engine on the branch `feature/phase-2`), measurable targets (energy per embedding first), schedule by week with dates (table `tab:p2-weeks` and Gantt chart `figures/phase2_gantt.tex`), milestones and risks. Follows `docs/decisions/0013-phase2-direction-and-schedule.md`. The supervisor asked (2026-12-17) that phase 1 report what was done, above all the design, and a concrete plan for the next phase. The plan names tasks, never who does them. | `docs/next-steps.md`, `docs/hw/06 - Open Issues.md`, `docs/hw/op_engine.md` and `hw/synth/reports/{op_engine,tpu_top,system_ops}/` on `feature/phase-2` (numbers only from those reports), decisions 0004 and 0010 |
| Appendix A Register Map (`appendix/a-register-map.tex`) | Register table and fields | `docs/hw/03 - Register Map.md` |
| Appendix B Test Plan (`appendix/b-test-plan.tex`) | All tests T01–T19, requirements checked, status | `docs/hw/05 - Verification Plan.md` |

## Level of detail

- **The project is the accelerator** (team decision, 2026-12-14,
  `docs/decisions/0011-report-focus-on-accelerator.md`). Every chapter keeps the accelerator in
  front: its design, its verification, its accuracy, timing, resources, speed and power. Software
  on the PS, the golden model as a tool, the retrieval demo, the host tools and the comparison
  with laptop processors and GPUs are still reported, as far as the reader needs them, but
  briefly: the result in one or two sentences or a short paragraph, the numbers other chapters
  use, a figure only when it shows something about the accelerator, no tables that repeat a
  figure. This is a rule of proportion, not a ban: what must be said is said. When a section
  grows, cut these parts first. Chapter 6 was cut by about 30 % on that date for this reason (RAG table,
  per-step table, GPU table, repeatability and power-trace charts removed).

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
