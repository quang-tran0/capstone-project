# 0011. The report is about the accelerator; other parts stay short; only common charts

- Date: 2026-12-14
- Status: Accepted
- Decided by: the team, while reviewing chapter 6

## Context

The capstone project is the FPGA accelerator: the PL core (`tpu_top`) that runs the GEMM jobs of
MiniLM on the KV260, together with the integer arithmetic it implements. The report also has to
describe what surrounds it: the bare-metal software on the PS, the golden model, the retrieval
(RAG) demo, the host tools, and comparisons with a laptop CPU and GPU.

While charts were added to chapter 6 (2026-12-14), the chapter grew to about 7,400 words and eight
charts in about 20 pages. Parts of it were about the surroundings rather than the accelerator: a
table of retrieval queries, a per-step time table repeated by a chart, a GPU latency table and a
full page of GPU discussion, repeatability box plots, a power trace. Some charts were unusual
types (CDF on a log axis, roofline, box plots) and three repeated a table of the same section. The
team asked twice to cut back, and asked that the rule be written down so that it does not have
to be repeated to every agent.

## Decision

1. **The accelerator comes first in every chapter**: its design, its verification, the accuracy
   of the arithmetic it implements, its timing and resources, its speed and power on the board.
2. **The rest is still reported, but briefly.** The PS software, the golden model as a tool, the
   RAG demo, the host tools and the comparisons with other processors are described as much as
   the reader needs to understand and trust the accelerator results, and no more: the result in
   one or two sentences or one short paragraph, the numbers that other chapters rely on, a figure
   only if it shows something about the accelerator. This is a rule of proportion, not a ban:
   anything that must be said (a requirement, a limitation, a number used elsewhere, a
   comparison that places the result) is said.
3. **No duplication.** A chart does not repeat a table of the same section; keep the one that
   reads better. A table does not repeat a chart.
4. **Only common chart types** that every reader knows: bar charts, line charts over a length or a
   size, scatter plots. No CDFs, roofline plots, box plots or dual y axes; a log axis only when
   values span orders of magnitude (board against ARM only or a GPU). The team does not want
   charts that look like a display of knowledge. If a point would need an unusual chart, it is
   stated in one sentence with its numbers.
5. When a chapter grows too long, cut the surrounding material first, never the accelerator
   results.

## Reasons

- The scope of the project is the accelerator (title, objectives, requirements Q1-Q9); the
  surroundings exist to run and measure it.
- Long passages on the software, the demo or the GPU hide the main results and make the report
  longer without making the accelerator clearer.
- Common charts can be read by every committee member without explanation; unusual ones invite
  questions about the chart instead of the result.

## Consequences

- Chapter 6 was cut on 2026-12-14 from about 7,400 to about 5,000 words: removed the RAG query
  table, the per-step time table (the chart stays), the GPU latency table and the GPU chart, the
  repeatability, power-trace, benchmark, resource and per-job charts. Their key numbers stay as
  sentences (for example 99.7 % of 18,506 benchmark sentences at cosine ≥ 0.998; GPU 229
  sentences/s and 0.21 J per sentence, used by chapter 7). Chapter 6 keeps four charts: accuracy
  against length, latency against length, synthetic GEMM jobs, time per step.
- The rule is written into `docs/report/guidelines/04-structure.md` (Level of detail) and
  `docs/report/guidelines/07-figures.md` (Charts), and pointed to from `docs/report/CLAUDE.md`.
  Agents editing the report must follow it without being told again.
- Chart data still comes only from `results/` through `sw/host/plot_results.py`.
- `figures/perf_host.tex` and its CSV files stay in the repository: the Vietnamese copy of the
  report (not tracked) still uses them.

## Affected files

- `docs/report/sections/06-evaluation.tex`
- `docs/report/guidelines/04-structure.md`
- `docs/report/guidelines/07-figures.md`
- `docs/report/CLAUDE.md`
- `sw/host/plot_results.py`
