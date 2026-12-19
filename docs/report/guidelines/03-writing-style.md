# 03. Writing style

The report is written in the **voice of a scientific report**: it tells the problem, the solution
and the results to a reader who does not know the project (committee, reviewer). It is not
written as technical notes or an internal spec (`docs/hw/`).

## Easy to read (team request, 2026-12-13)

Besides a professional tone, the text must be easy to read and easy to understand, both for the
team and for a lecturer who has not followed the project. A paragraph succeeds when a reader
outside the team gets its point on the first reading.

- Say the point first, then the detail: the first sentence of a paragraph states its message
  ("The accelerator spends 82% of a sentence waiting for the PS"), the rest supports it.
- One idea per sentence. Split a sentence that carries two clauses joined by "which", "while" or
  a long parenthesis. Aim for sentences under about 25 words.
- Short does not mean choppy. Ideas that belong together go in one sentence or are linked
  ("therefore", "because", "but", a colon); a fact and its reason are not split into two bare
  sentences. Avoid runs of short sentences that all start with "It", "The model" or "This", and
  vary the openings. Read the paragraph aloud: if it sounds like a list, join or link its
  sentences (team request, 2026-12-19, after the sentence-shortening pass made paragraphs choppy).
- Explain a term or a number the first time it matters: what it measures and why the reader
  should care ("95.8% of peak, that is, the array does useful work in 23 of every 24 cycles").
- Give each number a comparison point (a baseline, the peak, the target) so the reader can tell
  whether it is good.
- Prefer plain words to jargon when both are exact: *use* rather than *leverage*, *about* rather
  than *approximately* where precision is not lost. Keep the technical terms of the table below.
- Write in plain English. The writers and many readers are Vietnamese engineers, not native
  speakers: use common words, and keep rare or literary ones out even when they sound more
  polished. For example, write *stored passages* not *corpus passages*, *an extra step* not *a
  detour*, *limits* not *caveats*, *take most of the time* not *dominate*, *drops* not *dips*,
  *plenty of* not *ample*, *how closely the model is kept* not *fidelity*. Technical terms of the
  field (slack, wavefront, systolic, quantization) stay. Flowing, linked sentences are still
  wanted; only the vocabulary is kept simple (team request, 2026-12-20).
- Lead the reader through a chain of reasoning with signposts ("First", "As a result", "This
  means"), and end a section with what its result implies for the next one.
- Before finishing a paragraph, reread it as an outsider: if a sentence needs a second reading,
  rewrite it.

## Language

- English, **American** spelling: *behavior, color, optimize, modeling, center, analyze*. Not
  *behaviour, colour, optimise, modelling, centre*.
- Full sentences; present tense for the design ("The array computes..."), past tense for what was
  done and measured ("The design was placed and routed at 200 MHz").
- First person plural ("we") for what the team did, decided or plans ("we chose", "we plan"),
  never "the team" in the chapters (team request, 2026-12-20). Otherwise prefer the design or the
  module as the subject.
- No gendered pronouns for real people. Write around pronouns.
- LTeX-style grammar warnings on technical terms are usually false alarms. Do not change a
  correct term only to silence a warning.

## Paragraphs and chapters

- Only a long chapter (System Design, Implementation, Verification and Evaluation) opens with an
  introductory paragraph saying which question it answers and which parts it has, and ends with a
  short summary paragraph. Short chapters (Introduction, Background, Related Work, Conclusion,
  Plan for Phase 2) start directly with their first section and have no summary (team request,
  2026-12-19: such paragraphs said nothing in short chapters).
- Each section opens with at least one lead-in sentence before a table, figure or list.
- Each table and figure has a **lead-in sentence in the body** that refers to it with
  `\cref{...}`, placed before the float, saying what the reader should see in it. No "orphan"
  floats.
- A section about a hardware block follows the order **Problem → Position in the Design →
  Interface → Operation → Functional Requirements → Implementation Results**. The report may merge
  or shorten parts (see `04-structure.md`), but keeps that line of argument.
- Bullet lists only for things that really are lists (features, assumptions, the chapter overview
  in Report Structure: one item per chapter, team request of 2026-12-20). Arguments are
  written as paragraphs.

## Never write

- Maintenance notes or messages to later editors ("TODO update this", "see the RTL for details",
  "this section will be expanded"). Use `\todo{}` for missing work.
- Boilerplate repeated in several places. A general sentence (for example "timing is post-route,
  not a test on the board") is said **once**, in the best place, and referred to afterwards.
- Subjective judgments without numbers ("very fast", "highly efficient"). Replace them with a
  number and its source.
- Undeclared abbreviations. Every abbreviation uses `\ac{...}` (see `05-latex.md`).
- Paths of the repository and names of files or scripts ("taken from `sw/results/bench.json`",
  "the specification in `docs/hw/`", "the script `check_gemm_job.py`", "paths under `hw/rtl/`").
  The committee does not open the repository: such pointers read like an internal spec. Say what
  was done ("a reference function", "a script recomputes every product"), not where it is
  stored. Traceability of numbers is kept outside the report, in `docs/research/data-log.md` and
  the README of each `results/` folder (`01-integrity.md`). Chapter 6 says once, in general
  terms, that the raw measurements and scripts are archived with the project sources. Names of
  public artifacts (a Hugging Face dataset, the published ONNX model) are allowed, preferably as
  citations. (Team decision, 2026-12-14.)

## Requirements and tests are named, not coded (team decision, 2026-12-14)

Write "the latency targets", not "Q8". In the body, a requirement is called by its name in
`tab:requirements` (Model, Input size, Platform and clock, Hardware/software split, Bit-exactness,
Accuracy, Processor software, Latency, Schedule), and in a sentence as "the accuracy target", "the
bit-exactness requirement", and so on. Test identifiers (T01–T19) and block requirement
identifiers (R1, GT4) appear only in the test plan appendix. Reason: none of the sample reports
codes its requirements; codes read like an internal specification. The specs in `docs/hw/` keep
their codes.

## Consistent terms

Use exactly one name throughout the report:

| Use | Do not use |
| --- | --- |
| systolic array (16×16, output-stationary) | systolic matrix, PE grid |
| processing element (PE) | cell, MAC unit (when meaning the PE) |
| GEMM job | task, operation (when meaning one GEMM run) |
| programmable logic (PL), processing system (PS) | FPGA side, ARM side (in formal text) |
| golden model | reference model, software model (when meaning `model/golden/`) |
| scale $m \cdot 2^{-n}$ | a scaling factor of unstated form |
| Q.16 | Q16.16, fixed-point 16 (when meaning wide tensors) |
| per-token / per-channel scale | a vague "dynamic scale" |
| post-route timing | timing (without the stage) |

Module, signal and parameter names always use the macros (`\module{}`, `\sig{}`, `\param{}`), not
plain text.

## Numbers in the text

- With units, separated by a thin space: `200\,MHz`, `0.490\,ns`. Or use `siunitx` if it is
  loaded.
- Thousands separated by a thin space, `14\,011` or `\num{14011}`, as `siunitx` and the generated
  tables print them (the report has always used this; the earlier rule "commas" was never applied
  and was corrected on 2026-12-20). Four-digit numbers may stay unseparated in dimensions (1536).
- A resource percentage goes with the absolute number: "14,011 LUTs (12.0%)".
