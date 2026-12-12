# 0005. Develop the capstone into a research paper

- Date: 2026-12-12
- Status: Accepted
- Decided by: the team

## Context

The team wants to turn the capstone into a peer-reviewed paper. A paper needs a contribution
that published work does not already cover, and data that supports it. A capstone report does
not: it can describe a working system without claiming novelty.

A literature survey already exists: [`docs/research/related-work.md`](../research/related-work.md)
(OpenAlex, 2026-11-27, 3 832 papers collected, 727 kept by keyword screening, about 90 abstracts
read; screened list in `docs/research/screened-papers.csv`, scripts in `docs/research/scripts/`).
It lists what others have already done (BERT and integer-only BERT on FPGA, QKV GEMM on the
KV260 itself, hardware softmax and LayerNorm) and five gaps it did not find covered: an encoder
that produces sentence embeddings for RAG on an FPGA, a multilingual model (with Vietnamese) on
an FPGA, a bit-exact golden model as the reference for hand-written RTL, calibration-free
per-token / per-channel quantization judged by embedding cosine, and all six matrix products of
a layer on one RTL GEMM engine at 200 MHz. Its own limits: abstracts only, keyword screening,
one index.

## Decision

1. The paper targets the gaps of the survey. A gap may be claimed only in the words the survey
   supports ("in our survey of OpenAlex up to 2026-11-27", with the survey's date), and only
   after the closest works have been checked in full text (section 4 of the survey lists them). Before a submission the
   survey is rerun and its date updated.
2. `docs/research/related-work.md` stays the single place for the survey: new searches, works
   read in full, and changes to the gaps go there.
3. Every measurement that may go into the paper is logged in
   [`docs/research/data-log.md`](../research/data-log.md) with what is needed to reproduce it:
   date, git commit, bitstream or runner build, board, command, and the raw output file.
4. Work is prioritized by the paper evidence it produces.

## Data the paper needs

From section 3 of the survey, plus what each gap needs as support. None of it is measured on the
board yet; the report's latency figures are cycle-based estimates.

- Latency end to end and of the PL part alone, measured on the board.
- Baseline on the same board with the ARM cores only (the survey names ONNX Runtime INT8 on the
  Cortex-A53).
- Resources and clock (in `hw/synth/reports/`).
- Power and energy (fps/W or mJ per sentence, the units FQ-BERT and ELBERT report), with the
  measurement method.
- Retrieval quality (Recall@k, MRR) on a public set, not only cosine against float on the
  22 sentences of `model/report.md`; Vietnamese data for the multilingual gap.
- For the quantization gap: per-token / per-channel against per-tensor scales, measured with a
  script that is in the repo. The report's "about 0.85 with per-tensor scales" (chapter 2) comes
  from `model/numpy/README.md` section 15 (cosine 0.847–0.914 for an older per-tensor design, on
  20 passages); no current script reproduces it, so it must be remeasured before it goes into a
  paper.

## Consequences

- `CLAUDE.md` gets a standing rule (Research data and novelty claims).
- New file `docs/research/data-log.md`.

## Affected files

- `CLAUDE.md`, `docs/research/data-log.md` (new), `docs/decisions/README.md`
