# 07. Figure rules (TikZ)

> Moved from `docs/draft/FIGURES.md` when the draft was removed (last version in commit
> `95bce58`). Figure numbers in the lesson log are those of the old draft.

Rules for every TikZ figure in `docs/report/figures/`, and the lessons behind them. Read this before
drawing or changing a figure. When a review asks for a figure fix that no rule covers yet, add the
rule here and a line to the [lesson log](#lesson-log).

## What the team looks for

Distilled from the review requests in the [lesson log](#lesson-log). When asked to "fix" or
"make nicer" a figure without details, check these first:

- **Order**: everything on a grid, straight lines, symmetric entries. Untidy = arbitrary
  positions and bends.
- **Air**: no label, arrow or box touching another element or a border. When space is short,
  make the figure roomier (longer arrows, wider gaps); never squeeze text.
- **Contrast**: nested elements in clearly different tones; colour encodes meaning, used the same
  way in every figure.
- **Completeness**: every port and signal the text talks about is drawn.

## Workflow: render, look, fix

Do not judge a figure from its source. Render it, look at the image, fix, and render again until
the checklist below passes.

```bash
cd docs/report
tools/render_figures.sh                  # every figure
tools/render_figures.sh pl_submodules    # one or more, names without .tex
```

Each figure is built alone with the report's font size, fonts and TikZ styles
(`tools/figure.tex`, `preamble/figstyle.tex`), so the image is the one printed in `HK261-DAGD1-579.pdf`.
Output: `build/figures/<name>.png` (150 dpi) and `.pdf`. The script prints each figure's width and
marks `WIDER THAN TEXT` above 160 mm, the text width of the report. Then build the report
(`latexmk`) and check that the log has no `Overfull \hbox` from the figure.

## Checklist

A figure is done when every item holds. Go through them one by one on the rendered image.

1. **Width**: at most 160 mm (the script says so). No `Overfull \hbox` in `build/HK261-DAGD1-579.log`. A figure copied from the old spec that is only
   slightly too wide may be scaled in the chapter with `\resizebox{\linewidth}{!}{...}`, as long as
   no text drops below 7 pt; otherwise redraw it.
2. **Grid**: boxes that belong to one row share the same y; boxes of one column share the same x.
   Coordinates come from a few named values at the top of the figure (`\def\cA{...}` for columns,
   `\def\rA{...}` for rows), not from numbers scattered through the file.
3. **Box sizes**: boxes of the same kind and column have the same width and height. The text has
   clear space on both sides; it never touches the border.
4. **Straight paths**: a data path between two boxes of the same row or column is one straight
   line, centre to centre. Otherwise it has at most one bend (`-|` or `|-`). No short steps or
   jogs; if a path needs a step, move the box onto the grid instead.
5. **Fan-out**: one source feeding several boxes uses one trunk line with branches; a T junction
   gets a dot (`\fill ... circle (0.6)`), a plain bend does not.
6. **Entry points**: arrows enter and leave boxes at the middle of a side, or symmetrically when
   two arrows share a side. Equivalent inputs (A and B of the array) enter the same way.
7. **Control vs. data**: control is dotted and has its own route. It never runs on top of, or right
   next to, a data line; it does not cross data lines.
8. **Groups**: a group border (dashed box such as GEMM Tile) is crossed only by the paths that
   really enter or leave the group, once, at a right angle. A path never runs along a border or
   cuts through another group.
9. **Labels**: no label touches or overlaps a line, an arrow head or a border, and none sticks out
   of the figure. Labels of outside ports sit above their arrow, outside the outline.
10. **Contents inside boxes**: drawings inside a box (the PE grid of the array) stay inside it,
    centred, clear of its title and of the arrows that enter it.
11. **Legend**: every line style and fill used in the figure is in the legend (box kinds, data,
    control); legend texts share one baseline.
12. **Waveforms**: a waveform of a block shows every port in its port table, in table order
    (inputs, then outputs). A port left out is named in a comment in the figure file with the
    reason (for example `rst_n` held at 1). Values match the cycle table in the text.
13. **Consistency with the text and the RTL**: names, widths and connections in the figure match
    the port tables and the RTL; solid/dashed follows the module status.
14. **Colour contrast between container and contents**: a box drawn inside another (PE cells in
    the array, stages in a skew buffer) must be clearly a different tone from its container, not
    two shades of the same pale colour. Container: a very light blue (`arraybg`), never grey,
    which sinks into the white page; cells: a stronger indigo tint with a dark edge (`pefill`,
    `peedge`). The same array colours are used wherever an array is drawn, also as a small
    block inside an overview figure. Each hue has one meaning per figure
    (orange = A, teal = B, indigo = array) and no two meanings share a hue.
15. **Room for arrow labels**: a label on an arrow sits on a free stretch of that arrow, clear of
    every box and group border by at least 3 mm on each side. If the gap between two blocks is
    shorter than label + 6 mm, lengthen the arrow (move the blocks apart, keep the grid) instead
    of shrinking the font or pushing the label onto a border. Keep the gap in one named value
    (`\def\g{22}`) so all lanes move together.
16. **Side inputs into a block are symmetric**: when two sources feed one block from the same side
    (row and column scales into the Rescale Unit), place the sources mirror-wise (above the two
    ends of the main path), give each one bend, and enter at points symmetric about the middle of
    the block. The main data path stays one straight horizontal line through the figure; control
    (dotted) runs on a separate, short, straight route. A stacked block (`x16`) is entered on the
    top edge of the whole stack and left from its outermost edge.
17. **Waveform cycle lines stay behind**: the dotted cycle lines are drawn with
    `\begin{scope}[on background layer={semithick, dotted, gray}]`, so they pass behind the signal
    values and their labels (`timing/d/text` also has a white fill in `figstyle.tex`). A waveform
    that is too wide loses idle cycles at the end; it does not get a smaller time unit than the
    others, which would also misplace the `\extracode` cycle numbers.
18. **Same kind, same look**: within one figure, boxes of the same kind share fill and size
    (registers alike, logic alike), the device under test is logic (blue), never memory. A
    fan-out to two or more blocks has a dot on the junction (rule 5) in every figure, overview
    figures included.
19. **Mirror the symmetric parts**: when a block has a write side and a read side (FIFO pointers),
    or two equivalent outputs, draw them mirrored about one centre column, with the arrows out of
    the shared block leaving one edge at symmetric points.

## Datapath notation

Borrowed from the sample report (`docs/sample-report/`, Fig. 3.1 and 4.1-4.5) and from the usual
schematic conventions: the slash with a count for a multi-bit bus (IEEE Std 315 / IEC 60617), the
clock triangle for an edge-triggered input (IEEE Std 91 / IEC 60617-12). There is no standard for
block diagrams as a whole; these marks are the part every hardware reader knows. Use them where
widths and register boundaries are what the reader needs (RTL internals, system buses), not in
every figure.

20. **Bus widths**: a multi-bit wire whose width matters carries a slash and its width,
    `pic{bw=32}` on a horizontal wire (width above), `pic{bwb=..}` when the wire's name is
    already above it, `pic{bwr=..}` / `pic{bwl=..}` on a vertical wire. Widths come from the RTL
    or the port table. Single-bit wires get no mark. Place the slash on a free stretch, clear of
    arrow heads, borders and other labels (rule 15).
21. **Registers**: a flip-flop register is grey (`regfill`) with a clock triangle on its bottom
    edge: `reg` for a named register, `ffbar` for an unnamed pipeline register closing a stage.
    Combinational logic stays blue, memories orange. Do not hang anything on the clock triangle: when a wire
    leaves the middle of the bottom edge, move the mark aside (`reg, clk mark=-4.5mm`), the same
    way for every register of the figure.
22. **Detail line**: a box may carry one or two short detail lines under its title,
    `{Title\bdetail{detail}}` (enable/clear of a register, the role of a PS block). Keep them
    short enough that the box keeps the width of its column.
23. **Zoom**: when a figure shows one block of an overview in detail inside the same figure, join
    the block to the detail frame with two `zoom` lines (dashed grey) from its bottom corners to
    the frame's top corners. Prefer a separate figure when the detail is large.

## Print rules from publishers

From the IEEE author graphics guidelines and the usual practice of IC / FPGA accelerator papers
(architecture figure first, then microarchitecture, dataflow, timing, results). Figures print at
100 %, so the sizes below are the real ones.

24. **Font**: figure text is sans-serif (Latin Modern Sans, standing in for the Helvetica/Arial
    IEEE recommends); signal names stay typewriter, maths stays maths. Set once in
    `figstyle.tex` (`execute at begin picture={\sffamily}`); a figure never forces `\rmfamily`.
25. **Sizes**: no text under 7 pt; `\scriptsize` (8 pt in the 12 pt report) is the smallest size
    in a figure, and `\tiny` is not used (it was 5 pt in the 10 pt spec, below IEEE's 6 pt floor). Lines are at least
    0.5 pt. When a label no longer fits, make room (rule 15); do not go back to `\tiny`.
26. **Colour is not the only key**: a figure must still read in greyscale. Where colour tells
    two things apart (A orange, B teal), a label or the line style says it too.
27. **Dataflow edges carry shapes**: in a model or software flow, each edge gives the shape of
    the tensor on it ($L\times384$, $12\times L\times L$), as ML accelerator papers do.

28. **Overview figures show the hardware, not the tool flow** (team decision, 2026-12-15): the
    system figure draws the PS and the PL; the host PC appears only as the link that loads the
    board, and the host tools (golden model, image builder, measurements) are described in the
    text. The steps of a flow the text lists are numbered on the figure with `\stepno{n}`
    (`figstyle.tex`), placed on a free stretch next to the block or arrow of that step, and the
    marker is in the legend. Field and address widths that only a block figure needs stay in
    that block figure.

## Style

- Units: `x=1mm, y=1mm`. Shared colours and styles (`blk`, `mem`, `vc`, `planned`, `sig`, `lbl`,
  tikz-timing settings) are in `preamble/figstyle.tex`; do not redefine them per figure.
- Boxes carry a short plain title ("GEMM Loader", "A Buffer"), not the RTL module name; details go
  in the text next to the figure.
- Fill: `blkblue` logic, `blkorange` memory, `regfill` (grey) flip-flop registers, `blkgreen`
  verification. Border: solid when the RTL
  exists, dashed (`planned`) when it does not.
- Arrays and operands: `arraybg`/`arrayedge` for the array container, `pefill`/`peedge` for PE
  cells, `pehot` for a highlighted PE, `aline` (orange) for A, `bline` (teal) for B. All defined
  in `preamble/figstyle.tex`; do not redefine them in a figure.
- Fonts: `\small` in boxes, `\scriptsize` for everything else (group titles, arrow labels, port
  names, bus widths, detail lines). No `\tiny` (rule 25).
- One comment line at the top of each figure says what it shows and where it is included.

## Charts (pgfplots)

Charts of measured data are pgfplots axes in `figures/*.tex`, rendered like the other figures.

- Data comes only from `figures/data/*.csv`, written by `sw/host/plot_results.py` from
  `results/`; never type numbers into a chart. Rerun the script after a new measurement.
- Data file names use hyphens, not underscores (`board-latency.csv`): the `underscore` package
  breaks file names with `_` inside pgfplots. pgfplots is loaded before `underscore` in
  `preamble/packages.tex` and `tools/figure.tex` for the same reason.
- Styles are in `preamble/figstyle.tex`: `chart` and `halfchart` (two charts side by side,
  74 mm × 62 mm each, enlarged on 2026-12-20 because the panels read too small) and one style per platform, the same in every chart (`s board` indigo = KV260
  PS+PL, `s arm` grey = ARM only, `s cpu*` orange = host CPU, `s gpu*` teal = host GPU).
- With six or more series the legend goes below the axis (`at={(0.5,-0.26)}, anchor=north`) so
  that it never covers data; check this on the rendered image.
- Only common chart types that every reader knows (team request, 2026-12-14): bar charts, line
  charts over a length or a size, scatter plots. No CDFs, roofline plots, box plots or dual y
  axes: they look like a display of knowledge and need explaining. If a point needs such a
  chart, say it in one sentence with the numbers instead. A log axis only when the values span
  orders of magnitude (board against ARM only or a GPU), with plain numbers as tick labels.
- Do not draw a chart that repeats a table of the same section; keep the one that reads better.
- One measurement, two views (team request, 2026-12-14, after the sample report): most charts
  are two `halfchart` panels titled `(a) ...` and `(b) ...` in one figure, for example the
  summary and the detail, or the same data per item and per group. The caption names what each
  panel shows; the text refers to them as "Panel (a) of \cref{...}" (chktex rejects a sentence
  that starts with a parenthesis). When both panels share series, give one legend below both.
- The same series keeps the same style in every chart: `e design` (this design), `e pt`
  (per-tensor scales), `e ort` (ONNX Runtime INT8), `e torch` (PyTorch INT8), `e fp32`.
- A reference line (a requirement such as 0.998, or the peak of the array) is dashed and
  labelled on the line, not in the legend.
- Every figure and table appears where the text cites it (team request, 2026-12-20: floats that
  drifted to the top of a later page, splitting a sentence, made the text hard to follow). Use
  `[H]`, right after the paragraph that cites it; never `[tbp]`. Change the text only when that
  also makes it easier to follow, not merely to make a float fit; a float that does not fit
  starts the next page. Fig. 1.1 is cited at the end of Section 1.1, not after the first
  paragraph: it shows the KV260, which the third paragraph introduces, and with `[H]` after the
  first paragraph it left half of the first page blank. A full-page figure such as the system architecture uses `[p]`, with its environment placed
  right after the sentence that cites it, so that it comes on the next page.
- One bar per category with its own colour: one `\addplot` per bar with
  `restrict x to domain=i:i`, `bar shift=0pt`; if the axis labels collide, drop them
  (`xtick=\empty`) and let the legend name the bars.

## Lesson log

Each entry: date, figure, what was asked, the rule it produced.

| Date | Figure | Request | Rule |
| --- | --- | --- | --- |
| 2026-12-07 | `pe_stall_wave` (Fig. 4.2) | The PE waveform was missing signals (`b_in`, valids, `acc_clear`, `b_out`). | 12 |
| 2026-12-07 | `array_structure` | Labels drawn on top of arrows and of other labels; found only after rendering. | 9, workflow |
| 2026-12-07 | `pl_submodules` (Fig. 1.2) | Arrows were misaligned: stepped paths (A Buffer to Skew Buffer A, Scale & Bias to Rescale Unit), Skew Buffer B entering the array at a corner, a jog in the loader fan-out, the dotted control line on top of the data bus, the output path cutting through two group borders, boxes of uneven width, figure 0.4 mm wider than the text. Redrawn on a 4 x 5 grid. | 1-8, 11 |
| 2026-12-07 | `pl_submodules` | While fixing: the PE grid drawn outside the array box, a box touching its group border, port labels over the outline, a box of one column narrower than the others. Each was seen only on the rendered image. | 3, 9, 10 |
| 2026-12-07 | `array_structure` (Fig. 4.3), `skew_lanes` (Fig. 4.8) | PE cells and the array background were two near-identical pale blues; asked for a more harmonious, contrasting scheme. Moved to shared colours: neutral grey container, light-indigo cells with a dark-indigo edge. | 14 |
| 2026-12-07 | `skew_lanes` (Fig. 4.8) | The orange and teal `out_data[...]` labels sat right against the array border. Gap between skew buffers and array widened from 11 to 22 mm, labels centred in it. | 15 |
| 2026-12-07 | `rescale_context` (Fig. 4.15) | Diagram looked untidy: scale arrows landing at arbitrary points of the stack, a control line folding back over the drain, the output arrow starting off-centre. Redrawn on a 3 x 2 grid with the scale tables mirrored above both ends. | 2, 6, 16 |
| 2026-12-07 | `pl_submodules` (Fig. 1.2), all array figures | Use the same array colours in Fig. 1.2; the grey container background sank into the page, make it a light blue instead. | 14 |
| 2026-12-07 | array colours (Fig. 1.2, 4.3, 4.8) | Several palettes were tried (white-cell, coral/teal, petrol); the team kept the light-blue container and indigo cells, only with a slightly lighter cell fill (`pefill` 228,234,252, `pehot` 186,202,248). A container must never take the colour of a data path (a petrol array looked like Skew Buffer B). | 14 |
| 2026-12-07 | all remaining figures (1.1, 3.1, 4.2, 4.6, 4.7, 4.9, 4.11-4.14, 4.16, 4.17, 6.1, 7.1) | "Fix all remaining figures." Found: two figures wider than the text (4.16, 4.17); cycle lines crossing data labels in every waveform; FIFO internals with jogs, a long detour for `level` and parallel lines; labels touching group borders (1.1, 7.1); the layer-loop border touching boxes (6.1); a DUT drawn as memory and a fan-out without a dot (7.1); the old white/blue PE grid in 3.1, 4.9, 4.12; outputs sharing one arrow and side-by-side control lines (4.13). Fig. 2.1, 4.1, 4.5, 4.10 passed unchanged. | 1, 5, 9, 14, 15, 17-19 |
| 2026-12-11 | `system_overview` (1.1), `pl_submodules` (1.2), `pe_internal` (4.1), `rescale_internal` | Apply the style of the sample report where it helps. Added bus-width slashes, grey registers with clock marks, detail lines in boxes; kept the team's colours. A pic drawn on a path with `->` inherits the arrow tip: pics use `\draw[-, ...]`. | 20-23 |
| 2026-12-11 | all figures | Match how IC/FPGA papers and IEEE guidelines present figures. Sans-serif text, `\tiny` (5 pt) raised to `\scriptsize` (7 pt) everywhere, 0.5 pt lines; fixed what the bigger text broke (Rescale pipeline width, labels in the array figure, serif lane names in `skew_lanes`); tensor shapes on the edges of `sentence_flow`. | 24-27 |
| 2026-12-11 | `gemm_tile_internal` | Bring the new GEMM Tile figure to the rules. Port labels `in_b` and `fields` crossed the group border; registers drawn as plain boxes; the `busy` port missing; no bus widths. Port names moved outside the border, registers grey with the clock mark moved off the outgoing wire, `busy` drawn mirrored with `cmd`, widths on the outside stretch of `in_a`, `in_b`, `out`. | 8, 9, 13, 19-21 |
| 2026-12-12 | `gemm_tile_internal`, `buffers_pingpong`, `skew_internal`, `rescale_internal`, `pl_submodules` | The step/clear arrow from the Sequencer turned into the west side of the array 1 mm before its head: it now drops straight into the top edge. Five figures were 0.9 to 11 mm wider than the text: shorter outside port stubs (GEMM Tile), cycle width 3.45ex for a 20-cycle waveform, stages on named columns closer to the labels (Skew Buffer), narrower register gaps with the width marks moved off the next box (Rescale), right part pulled in by 1.5 mm (PL submodules). Scaling was not an option: shrinking by even 0.9 % puts the 7 pt labels below 7 pt. | 1, 2, 6, 9 |
| 2026-12-14 | `system_architecture` (replaces `system_overview` as Fig. 4.1), `job_flow` | Draw the whole system in the style of a full-system macro-datapath of a sample report: host PC, PS and PL in nested groups, bus widths, the PL blocks down to the GEMM Tile; and a PS/PL flow of one job. First render: 1.6 mm wider than the text, a fan-out trunk crossing two boxes, PE cells outside the array box. Group labels looked struck through: a 400 dpi crop showed they overlapped the top of the boxes, not the border; groups now leave about 7.5 mm above the first row of boxes. `system_overview.tex` was removed (stale PS label, recoverable from git). | 1, 3, 9 |
| 2026-12-14 | `job_flow` (now a sequence diagram), `tile_order`, `sw_stack`, `sentence_flow` (two columns), `system_architecture` | Chapter 4 restructured like the sample report: numbered sequence diagram of one job with lifelines PS, DDR4, DMA, TPU top, following `job_run`; order of output tiles; software stack in layers above the hardware it drives; flow of one sentence with job dimensions. Message labels crossed the dashed lifelines: white fill behind them and shorter texts. The one-column sentence flow overflowed the page by 23 mm, and squeezing it made labels touch the boxes: two columns (attention half, feed-forward half) instead. The stack's layer labels overlapped the host group: host moved to a row on top. Repository paths removed from the host label. | 1, 4, 9 |
| 2026-12-14 | `system_architecture` (Fig. 4.1, redrawn) | "More technical, like the sample report: the path of the signals, the multiplexers." Redrawn as a macro-datapath: every buffer, mux/demux (trapezoids), register and FIFO of the TPU top with bus widths, the GEMM Tile as an L-shaped dashed group, PS and host above. The read-address lines must cross the B operand bus once: a bridge marks the crossing, allowed for address and control lines only. Placed with `[p]` on its own page. | 1, 9, Charts |
| 2026-12-14 | `acc_length`, `acc_bench`, `acc_pairs`, `res_util`, `roofline`, `power_profile`, `rep_latency` (Ch. 6) | "Several kinds of charts, splitting the data to analyse and compare it, like the sample report." Seven two-panel charts from `plot_results.py`. Writing the text from the data found two wrong statements in Ch. 6: the board latency does not repeat "within 0.1 ms" (up to 0.38 ms), and the power monitor was not read "about every 10 ms" (10 to 30 ms, median 17). Legends covering bars moved below the panels. | Charts |
| 2026-12-14 | Ch. 6 charts | "Plot common, easy charts; no unusual charts to show off." The CDF of the STS pairs became a bar chart of the share of sentences at 0.998 (Q6); the roofline became bar charts of the six jobs of a layer (rate, GOPS/W); the box plots of repeatability and the power trace were removed, their result kept as one sentence. | Charts |
| 2026-12-14 | Ch. 6 charts | "Are there too many charts?" Yes: 8 charts in about 20 pages, three of them repeating a table of the same section (benchmark scores, resources, jobs of a layer) and one not about the accelerator (laptop CPU/GPU). Those four were removed; chapter 6 keeps four charts (accuracy against length, latency against length, synthetic jobs, time per step), each showing what no table shows. `perf_host.tex` stays in the repository for the Vietnamese copy. | Charts |
| 2026-12-15 | `system_architecture` (Fig. 4.1, redrawn) | Review before the defense: the figure was dense and mixed the host tool flow with the hardware. Host band replaced by one Host PC box; steps 1-4 of one job numbered on the figure (`\stepno`), matching "Path of one job"; internal field and address widths (1147, 1136, 432, 11, 14) left to the chapter 5 figures; the space gained between the DMA and the TPU top holds the stream label. First render: step 1 label on the PS border, `cmd` against the GEMM Tile border, step 3 touching Skew Buffer A; fixed by moving SmartConnect 1:2 down 4 mm, centring `cmd` in its gap and putting step 3 next to the array. | 9, 15, 28 |
| 2026-12-16 | `rag_overview` (Fig. 1.1, new) | "Add a RAG illustration to the introduction so the reader is drawn in from the start." Drawn by the team (no external image, so no licence question): indexing and question rows, the two embedding steps shaded and framed as the part on the KV260, the language model shown as outside the project, one measured number (391 ms). First render: row labels touching the boxes, detail lines touching the borders; with `[H]` the figure left half of page 1 blank, so it floats with `[tbp]`. | 3, 9, 11, Charts (float placement) |
| 2026-12-20 | `array_structure` (Fig. 5.2) | "Ugly and unbalanced": the outline hugged the PE grid on the left and left a wide gap on the right, the example link labels touched their arrows, the `acc_out[2][2]` label and the control arrow crossed the outline. Redrawn with one margin on all four sides (`\m`), input and output stubs of the same length (`\io`), the module name centred under the figure and the control and tap notes moved to a legend row. Then "too big, over half a page": the example link labels (`a, a_valid`, `b, b_valid`) were dropped, since the caption already says what the orange and teal links carry, and the PE pitch went from 36 to 23 mm (width 151 to 105 mm). | 2, 9, 11, 15 |
| 2026-12-20 | All floats | "Figures should appear where they are mentioned": Fig. 1.1 (`[tbp]`) split a sentence at the top of page 2. Every float now uses `[H]` (full-page figures `[p]`, placed right after the citing sentence); Fig. 1.1 is cited at the end of Section 1.1. | Charts (float placement) |
| 2026-12-20 | `perf_host` (Fig. 6.6, back in chapter 6) | "There is no chart comparing the board with the laptop; add one so it is visual." Reverses the removal of 2026-12-14 at the team's request. Redrawn so it does not repeat `tab:latency-cpu` (six sentences of one session): (a) latency against length from the length sweeps, with the ARM-only line and the laptop GPU that the table lacks; (b) one bar per platform at 128 tokens (`host-128.csv`, written by `plot_results.py`), values printed on the bars. Legend of (a) in two rows below the panels so the figure stays under 160 mm. | Charts |
