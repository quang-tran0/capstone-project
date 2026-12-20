# 01. Academic integrity and sources of numbers

These are hard rules. Breaking them is worse than any presentation mistake.

## Numbers come only from sources in the repo

| Kind of number | Only source |
| --- | --- |
| Timing (WNS/TNS/WHS/THS), clock | `hw/synth/reports/<block>/timing_target.rpt` |
| Resources (LUT, FF, DSP, BRAM, URAM) | `hw/synth/reports/<block>/utilization.rpt`, `utilization_hier.rpt` |
| Module status | `docs/hw/00 - Hardware Index.md` |
| Accuracy (cosine, error) | `results/2026-12-15-accuracy-rag-example/` (made by `model/main.py`, D016); benchmarks: `results/2026-12-13-accuracy-benchmarks/` (D014), `results/2026-12-14-accuracy-per-tensor/` (D015) |
| Number formats, bit widths | `model/golden/` (golden model), `docs/guide/` |
| MiniLM model parameters | `docs/hw/02 - Architecture.md`, `model/golden/README.md`, model card (cited as `hf2021minilmmodel`) |
| Timing and resources of the whole system (PS + DMA + core) | `hw/synth/reports/system/` (built with `hw/bd/build_system.tcl`) |
| Measured on the board (latency, bit-exact, cosine), comparison with the laptop CPU | `results/<date>-<topic>/` and their entries in `docs/research/data-log.md`; the generated tables read `results/2026-12-13-kv260-board/bench.json` (D012: board latency and the cosine of the six sentences) and `results/2026-12-12-kv260-board/rag_process.json` (D002). Laptop latency (`tab:latency-cpu`, `fig:perf-host`) comes only from the idle run `results/2026-12-13-host-cpu-gpu/` (D010/D011), through `sw/host/plot_results.py` (`tables/latency-host.tex`); the laptop columns of `bench.json` are not baselines, because the laptop ran other jobs during that board session (data-log D012; team decision of 2026-12-20). `sw/results/` holds bring-up runs and is not a source of the report |
| Numbers of other works | Exactly as the original paper publishes them, with the measurement conditions (table `tab:related-results`) |

The measurement tables in chapter 6 are generated from `results/` by `sw/host/report_tables.py`
into `docs/report/tables/`; do not edit those files by hand, and rerun the script after a new
measurement. Laptop measurements vary between runs: quote only the current result file.

- For percentages, take the denominator from the Vivado report itself (the total resources of
  `xck26-sfvc784-2LV-c`), not from memory.
- A number copied into the report must match its current source. If a newer report differs from
  the number written, say so; do not choose which one is right on your own.
- An estimate (for example end-to-end run time) must be labeled as an estimate, with its
  assumptions.
- A result not yet measured on the real board must not be written as measured. Post-place-and-route
  timing is **not** a test on the board.
- A result that holds only on the current test set is written with that scope (for example "on
  the sentences evaluated so far"). Do not generalize.

## Citations

- Cite only documents verified to exist: found through a DOI, arXiv, the publisher's page or the
  vendor's documentation. If it cannot be found, do not cite it, even if you "remember" it.
- Cite a document only for what it says. Do not attribute to a paper a conclusion it does not
  draw.
- When comparing with other works (Related Work table), use only the numbers that paper
  publishes, with its conditions (board, precision, model). Do not convert to other units if the
  paper does not give enough data.
- An entry added to `bib/references.bib` must have all its fields (author, title,
  venue/publisher, year, DOI or URL). Leave a missing field empty instead of filling it in (for
  example, never invent page numbers).
- Removed from the list because they could not be verified: an IoT-J 2026 paper on the KV260, a
  thesis on BETO, QFlash. Do not add them back until their source has been found.

## Never invent details about people

- Acknowledgement, Declaration: do not add names of people, labs, funders or board lenders that
  the team has not provided. Leave a `\note{...}` asking for them.
- Do not use gendered pronouns for real people (supervisor, committee). Write around pronouns.
- Names, titles and committee roles exactly as the team provided them (see `02-appearance.md`,
  section Cover).

## When information is missing

Use `\todo{...}` (work to do) or `\note{...}` (question for the team). Both macros show only in
`draft` mode and are listed in `\listoftodos`. List the missing items in your reply.

## Images made by others (team decision, 2026-12-14)

- Every image not drawn or photographed by the team is cited in its caption ("Photograph:
  AMD~\cite{...}") and has a bibliography entry with the source URL and the access date. A figure
  redrawn from another work says "Adapted from~\cite{...}". Figures drawn by the team from their
  own design, and photographs the team took, need no citation.
- Check the license of the source before using an image. Free licenses (CC BY, CC BY-SA, public
  domain) allow reuse with attribution, as stated by the license. Vendor web sites usually do
  not: the AMD terms of use (`https://www.amd.com/en/legal/copyright.html`, read 2026-12-14)
  allow personal and informational use only, and forbid republishing without written permission.
  The KV260 photograph of chapter 2 (`figures/kv260_board.jpg`, the front view
  `2362834-kv260-product.jpg` of the AMD product page) was chosen by the team on 2026-12-14 and
  is cited to that page. Replace it with a photograph taken by the team before a paper is
  published, or ask AMD for permission.
