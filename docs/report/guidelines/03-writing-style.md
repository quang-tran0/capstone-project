# 03. Writing style

The report is written in the **voice of a scientific report**: it tells the problem, the solution
and the results to a reader who does not know the project (committee, reviewer). It is not
written as technical notes or an internal spec (`docs/hw/`).

## Language

- English, **American** spelling: *behavior, color, optimize, modeling, center, analyze*. Not
  *behaviour, colour, optimise, modelling, centre*.
- Full sentences; present tense for the design ("The array computes..."), past tense for what was
  done and measured ("The design was placed and routed at 200 MHz").
- First person plural ("we") only for the team's decisions. Otherwise prefer the design or the
  module as the subject.
- No gendered pronouns for real people. Write around pronouns.
- LTeX-style grammar warnings on technical terms are usually false alarms. Do not change a
  correct term only to silence a warning.

## Paragraphs and chapters

- Each chapter opens with an introductory paragraph: which question the chapter answers and which
  parts it has. Never put `\section` right after `\chapter`.
- Each section opens with at least one lead-in sentence before a table, figure or list.
- Each table and figure has a **lead-in sentence in the body** that refers to it with
  `\cref{...}`, placed before the float, saying what the reader should see in it. No "orphan"
  floats.
- A section about a hardware block follows the order **Problem → Position in the Design →
  Interface → Operation → Functional Requirements → Implementation Results**. The report may merge
  or shorten parts (see `04-structure.md`), but keeps that line of argument.
- A long chapter ends with a short summary paragraph or a sentence leading to the next chapter.
- Bullet lists only for things that really are lists (features, assumptions). Arguments are
  written as paragraphs.

## Never write

- Maintenance notes or messages to later editors ("TODO update this", "see the RTL for details",
  "this section will be expanded"). Use `\todo{}` for missing work.
- Boilerplate repeated in several places. A general sentence (for example "timing is post-route,
  not a test on the board") is said **once**, in the best place, and referred to afterwards.
- Subjective judgments without numbers ("very fast", "highly efficient"). Replace them with a
  number and its source.
- Undeclared abbreviations. Every abbreviation uses `\ac{...}` (see `05-latex.md`).

## Consistent terms

Use exactly one name throughout the report:

| Use | Do not use |
| --- | --- |
| systolic array (16×16, output-stationary) | systolic matrix, PE grid |
| processing element (PE) | cell, MAC unit (when meaning the PE) |
| GEMM job | task, operation (when meaning one GEMM run) |
| programmable logic (PL), processing system (PS) | FPGA side, ARM side (in formal text) |
| golden model | reference model, software model (when meaning `model/numpy/`) |
| scale $m \cdot 2^{-n}$ | a scaling factor of unstated form |
| Q.16 | Q16.16, fixed-point 16 (when meaning wide tensors) |
| per-token / per-channel scale | a vague "dynamic scale" |
| post-route timing | timing (without the stage) |

Module, signal and parameter names always use the macros (`\module{}`, `\sig{}`, `\param{}`), not
plain text.

## Numbers in the text

- With units, separated by a thin space: `200\,MHz`, `0.490\,ns`. Or use `siunitx` if it is
  loaded.
- Thousands separated by commas: 14,011 LUT.
- A resource percentage goes with the absolute number: "14,011 LUTs (12.0%)".
