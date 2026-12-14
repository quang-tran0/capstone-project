# Next steps (review of 2026-12-12)

A review of the code and the report on 2026-12-12, to be worked through by the team. Each item
says what evidence it gives the paper ([decision 0005](decisions/0005-aim-for-publication.md)).
When an item is done, delete it here (or strike it through) in the same commit, and log any new
measurement in [`research/data-log.md`](research/data-log.md).

Starting point: the complete model runs on the board, 79/79 sentences bit-exact with the golden
model, 390 ms for a 127-token sentence, the design meets 200 MHz.

## A. Report: quick fixes, no new measurement

1. **The abstract reports only the good figure.** It says "cosine ≥ 0.998 on 22 sentences", but
   on the board 21 of 79 sentences are below 0.998 (minimum 0.99518, mostly chunks of 80 tokens
   or more). Chapter 6 says so; the abstract does not. Add half a sentence on long sentences.
2. **Estimate against measurement.** Chapter 4 estimates ≈ 402 ms end to end, the board measured
   390 ms. Chapter 6 compares only the PL part (71.1 vs 72 ms). One sentence comparing the end
   to end figure validates the cost model of chapter 4 (a good point for the paper).
3. **The 0.85 per-tensor figure in chapter 2** comes from an older design
   (`model/golden/README.md` section 15) and cannot be reproduced now. See B3.
4. **Two open `\note`s:** who lent the board and the lab (`frontmatter/acknowledgement.tex`), and
   the dates of the phase-2 milestones (`sections/07-conclusion.tex`). The team must provide them.

## B. Data: mostly on the PC, no board needed

Because the board is bit-exact with the golden model, **every accuracy measurement of the golden
model on the PC holds for the board**. Accuracy data therefore does not need hours of board time.

1. **Accuracy on public benchmarks** (multilingual STS, a retrieval set with Recall@k and MRR,
   Vietnamese data). Required for gaps 1 and 2 of the survey; 22 or 79 sentences are too few for
   a paper. The team chooses and downloads the datasets; scripts in the repo never download.
2. **Cause of the error on long sentences.** `model/main.py` already compares layer by layer and
   step by step; run it on the worst chunk (85 tokens). Hypothesis, not measured: the softmax
   probability codes are 0..127, so when attention spreads over 128 tokens many small
   probabilities round to 0. The result decides Q6 and the fix for phase 2.
3. **Ablation: per-token/per-channel against per-tensor scales**, with a script in the repo.
   Evidence for gap 4 of the survey, and it replaces the 0.85 figure that cannot be reproduced.
4. **Power and energy per sentence** (currently "not measured"). Simplest: a power meter on the
   12 V input, idle against running. Without it, no comparison with FQ-BERT or ELBERT, which
   report fps/W.
5. **A stronger ARM-only baseline.** The current baseline is the team's own runner with the GEMM
   jobs on the CPU. The survey suggests ONNX Runtime INT8 on the A53 (under Linux); reviewers will
   ask for a baseline the team did not write.

## C. Code: optimize the PS side, which takes 82% of the latency

127 tokens = 390 ms, of which the PS takes 319 ms (quantization 101, softmax 55, LayerNorm 41,
GELU 41, stream packing and unpacking 71) and the PL only 67 ms
(`docs/report/tables/breakdown-long.tex`).

1. **NEON.** `sw/Makefile` builds everything with `-mgeneral-regs-only` (no SIMD), except
   `gemm_cpu.c` and `tokenizer.c`. Quantization, packing/unpacking, residual additions and GELU
   are simple integer loops that suit NEON.
2. **Use the 4 A53 cores.** The runner uses one core; tokens are independent in LayerNorm, GELU
   and quantization.
3. **Overlap the PS with the PL.** The CPU waits during each job (`job_run` polls the DMA) while
   the next job could be packed.
4. **Cosine search: the quickest win.** An 8-token question spends 13.2 ms of its 40 ms (33%) on
   comparing with 76 chunks (`docs/report/tables/breakdown-query.tex`). `op_cosine`
   (`sw/src/ops.c`) recomputes `reduce16` and `rsqrt` of the chunk vector at every question.
   Storing the reduced vector and the `rsqrt` of each chunk at indexing time keeps the result
   bit-exact and cuts the question latency by about a third. A few dozen lines.

Items 1–3 together could bring the end-to-end latency below 150 ms (estimate, not measured): the
main result of the paper's co-design part.

## D. Infrastructure and unfinished work

- **TFTP boot ([decision 0004](decisions/0004-load-board-over-tftp.md))** waits for the U-Boot
  command output from the board. First change needed: `mmu_init` must support EL2. Phase-2 plan
  in section E.
- **Q7** is now bare-metal C on the Cortex-A53 and is met by the runner; PYNQ is not a
  requirement of this phase, and whether phase 2 moves to Linux, with or without PYNQ, is open
  ([decision 0010](decisions/0010-q7-bare-metal-pynq-open.md)).
- **Module status table** (`docs/hw/00 - Hardware Index.md`) still shows `pe` as "being
  rewritten", while everything else says done; check whether that row is stale.
- **No figure of board measurements** (for example latency against number of tokens) in chapter
  6, only tables; one figure would read much better.

## E. Phase 2: replace JTAG with Ethernet (added 2026-12-13)

Everything between the laptop and the board goes over JTAG today, at about 0.73 MB/s. Two
costs follow. Writing the 126 MB model image takes about 170 s. That happens once per session,
plus once after `check_model.py`, which writes its jobs over the weights. Every command of a
sweep also costs 1–2 s of JTAG round trip (writing the tokens, polling the mailbox, reading the
result). That round trip, times hundreds of runs, is why one board measurement campaign takes
1–2 hours. Board latencies never include JTAG: they come from the PS timer and the PL `CYCLES`
register. So Ethernet makes measuring faster, not the results different.

It was left for phase 2 because the final measurements for the report were running, and because
changing the load flow just before the deadline puts a working, clean-reset flow at risk.

1. **U-Boot + TFTP (decision 0004, option 1).** U-Boot in the QSPI loads the bitstream, the
   runner and the model image from a TFTP server on the laptop and starts the runner. Close the
   gaps listed in 0004: U-Boot features (`tftpboot`, `fpga load`), `mmu_init` at EL2, the PS
   configuration under the Kria boot firmware (`pl_clk0`, PS-PL isolation, HPM0/HP0 ports), and
   a model check and chunk index at boot without JTAG. Gain: model load in seconds instead of
   about 170 s. The per-command JTAG round trip stays, because the host tools still use the
   mailbox over JTAG. Measure the load time and log it.
2. **Ethernet inside the runner (0004, option 4: lwIP on the GEM).** The host sends tokens and
   receives embeddings over UDP or TCP instead of the JTAG mailbox. Gains:
   - the 1–2 s per command disappears, so sweeps run many times faster;
   - the real end-to-end latency of a RAG query (network + board) can be measured, which is the
     number a paper reader expects for a RAG accelerator.

   Port `sw/host/tpu_jtag.py` users (`bench.py`, `sweep.py`, `rag_demo.py`, `check_model.py`,
   `power.py`) to a transport layer that can use either JTAG or the network, and keep JTAG as
   the fallback. 0004 rejected this option before the defense only because of the time it takes.
   Adopting it is a new decision record that supersedes the relevant part of 0004.
3. **Or Linux on the board (0004, option 3: Kria Ubuntu or PYNQ).** Networking comes for free,
   and Linux also enables two other phase-2 items: the ONNX Runtime baseline on the A53 (B5)
   and SOM power from `xmutil platformstats` (the same INA260 that `sw/host/power.py` reads over
   JTAG). The cost is that the PS software must run under Linux (UIO or a driver for the
   `axi_dma`, or PYNQ, which is not a requirement since
   [decision 0010](decisions/0010-q7-bare-metal-pynq-open.md)). Choose between 2 and 3 with a
   decision record before starting.

Paper evidence: steps 2 and 3 give end-to-end RAG latency and throughput over the network, and
step 3 gives the ARM ONNX Runtime baseline. Step 1 gives no new number, only faster runs.

## Suggested order

Without the board: A1–A2 (report), B2–B3 (golden model on the PC), C4 (cosine, in `sw/src`; no
RTL change, so no synthesis run). C1–C3 are larger and best done after the measurements for the
current report are complete, so that changed code does not drift from the numbers in the report.
