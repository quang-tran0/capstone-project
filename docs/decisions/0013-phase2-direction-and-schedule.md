# 0013. Phase 2: everything in the PL, energy per embedding as the output, results by end of February 2027

- Date: 2026-12-19
- Status: Accepted
- Decided by: the team, after review of the report by the supervisor

## Context

Phase 1 (up to December 2026) was a feasibility study. The board runs the whole model, bit-exact
with the golden model: 391 ms and 1.52 J for a 128-token sentence (results/2026-12-13-kv260-board).
On the board it ran only texts collected by the team (an operating-systems course chapter,
sample questions). Its result was the best-matching chunk for a question. The public benchmarks
(STS, Tatoeba) were scored only with the golden model on a PC, for accuracy. So the design was
never measured on common datasets and cannot be compared numerically with published work. The
integer operators on one PS core take 69-82 % of the latency.

The supervisor found the "top chunk" output weak as a result and asked for an output in a
measurable unit, preferably energy-based, since the KV260 is an edge device, and for a plan that
says what is done in each week. The team also plans to submit a paper to a conference in
March 2027 (decision 0005).

## Decision

1. **Everything in the PL.** Phase 2 moves all operators of the encoder layers into the PL:
   first the Operator Engine already designed on `feature/phase-2` (quantization, LayerNorm,
   softmax, GELU), then the residual additions and stream packing, so that activations stay on
   chip between the jobs of a layer. The timing of the larger design is then optimized again,
   never by lowering the clock.
2. **Measurable output: energy per embedding.** The figure of merit is the energy per embedding
   (mJ per embedding, or embeddings per joule), measured on the K26 module with its INA260
   sensor, reported with the latency and the accuracy. It is reported at 128 tokens and as an
   average over each public dataset. The best-matching chunk is no longer reported as the result.
3. **Public datasets and published baselines.** The board is measured on public datasets (to be
   chosen; the STS benchmark and Tatoeba are already prepared). The results are compared with
   the laptop CPU/GPU, the Cortex-A53 alone and published KV260 accelerators
   (`docs/research/related-work.md`, section 5) in the same units.
4. **Schedule** (week 1 starts Monday 2027-01-04):
   - weeks 1-8 (January-February): implementation, measurement and comparison. Results frozen by
     2027-02-28. Week 5 (1-7 Feb) is light for Tết.
   - weeks 9-10 (1-14 March): the paper.
   - weeks 11-12 (15-28 March): revise the capstone report with the results and submit it.
   - from 29 March: supervisor feedback, fixes and completion.
   Milestones M1-M6 and the task of each week are in chapter 8 of the report
   (`tab:p2-weeks`).
5. Targets, as estimates from phase 1: at most 0.6 J per embedding (at least 1.7 embeddings per
   joule) and at most 150 ms at 128 tokens. Basis: PL jobs 72 ms today, the Operator Engine about
   19 ms for the 12 layers (`docs/hw/op_engine.md` on `feature/phase-2`), and the module draws
   about 4.2 W running jobs.

## Reasons

- An energy figure can be measured, reproduced and compared across platforms. It is what matters
  for an edge device, and recent KV260 works report energy-based figures (GOPS/W, tokens/J).
- With the operators on the PS, the PL accelerates only 17-29 % of the latency. The Operator
  Engine is already designed and verified in simulation, so it is the shortest path to a large
  gain.
- Results on public datasets are needed both for the paper and for a fair comparison.

## Consequences

- Report: chapter 8 rewritten (direction, targets, weekly schedule, Gantt chart). Chapter 1 states
  the problem, what is solved, how, and the limits of an edge board. Chapter 3 is cut to about one
  page and compares with recent KV260 works.
- Measurement: `sw/host/power.py` must report the energy of each embedding, not only the mean
  power per mode. Every number goes in `results/` with a data-log entry (decision 0005).
- Overlapping tiles, the Linux decision (0010) and a UVM bench of the TPU top become extensions.
- Open: the name and deadline of the March conference, the date of the final defense, and the
  public retrieval datasets (`\note` in chapter 8).

## Affected files

- `docs/report/sections/08-phase2-plan.tex`, `docs/report/figures/phase2_gantt.tex`
- `docs/report/sections/01-introduction.tex`, `docs/report/sections/03-related-work.tex`
- `docs/report/guidelines/04-structure.md`
- `docs/research/related-work.md` (section 5)
