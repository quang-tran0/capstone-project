# 0014. Phase 2: the best software platform for each task; PYNQ planned for the application, bare metal kept

- Date: 2026-12-20
- Status: Accepted
- Decided by: the team, after comparing PYNQ with bare metal
- Supersedes: the open phase-2 question of [0010](0010-q7-bare-metal-pynq-open.md) (its phase-1
  decision, Q7 = bare-metal C, still holds for phase 1)

## Context

Decision 0010 made the phase-1 software bare-metal C (requirement Q7) and left open whether phase 2
moves the software under Linux (Kria Ubuntu), with or without PYNQ. It listed what PYNQ would bring
and cost, and suggested measuring before deciding. Decision 0013 set the direction of phase 2:
every encoder operator in the PL, energy per embedding on public datasets, results by
2027-02-28. The team now wants to use the benefits of PYNQ in phase 2.

## Decision

- No software platform is a requirement of phase 2. The team uses whichever platform is best
  suited to each task, judged by measurement, and may change the choice when the results show a
  better one.
- The plan is to run the application side under Kria Ubuntu with the PYNQ framework, for the
  benefits listed under Reasons.
- Python on the board does the application side: tokenizer, model-image loading from the SD card,
  the RAG application, the measurement scripts and a Jupyter notebook for the demonstration.
- The parts that must be fast and bit-exact (the job driver, the integer operators still on the
  PS, cache handling) stay in C, built as a shared library called from Python (ctypes or cffi).
- The bare-metal runner is kept: one sentence (128 tokens) is measured on both platforms
  (week 6, milestone M2), the measurements for the paper use whichever gives the more reliable
  figures, and every figure states which platform it comes from.
- Fallback: if the PYNQ set-up is late, or its cost per sentence is too high, the phase-2
  measurements are made with the bare-metal runner, which already drives the operator jobs, and
  PYNQ is kept for the demonstration.

## Reasons

- Boot from the SD card instead of loading the 126 MB model image over JTAG in about 3.5 minutes
  at every power-on: every round of measurements becomes shorter.
- The whole RAG system runs on the board without the host PC, which is what an edge device
  should show; Python gives the Hugging Face tokenizer, NumPy and the golden model on the board.
- Ready drivers (`pynq.allocate`, `pynq.lib.dma`); the AXI DMA is already in simple mode.
- The four Cortex-A53 cores through ordinary threads.
- A notebook demonstration is easier to follow for the committee than the UART console.
- The costs listed in 0010 (call overhead per job, less regular timing, set-up work, CMA size)
  are handled by keeping the time-critical code in C and the bare-metal runner as the reference.

## Consequences

- Report: chapter 8 gains a fourth direction point "The best software platform for each task"
  (PYNQ planned, with its benefits), week 1 prepares the image, week 6 replaces "stand-alone
  boot" with booting under PYNQ and timing one sentence against the runner, milestone M2
  includes the choice of the measurement platform, a fallback is added to the risks, and
  "a decision on Linux" leaves the list of extensions. Chapter 1 (stretch goals) and chapter 7
  (limitation "Loading the board") point to it. The Gantt chart is unchanged (the work fits in
  weeks 1 and 6).
- Decision 0004 (U-Boot and TFTP) stays as an alternative way to load the bare-metal runner.
- `CLAUDE.md` and the status note of `docs/hw/04 - Programming Model.md` point to this record.
- To do on the board: a Kria Ubuntu + PYNQ image matching the Vivado version of the block design,
  an overlay (bitstream + hardware handoff), CMA large enough for the job buffers; then the
  measurement of one small job and of one sentence against the runner, logged in
  `docs/research/data-log.md` with its raw output in `results/`.

## Affected files

- `docs/report/sections/01-introduction.tex`, `07-conclusion.tex`, `08-phase2-plan.tex`
- `docs/decisions/0010-q7-bare-metal-pynq-open.md` (status), `docs/decisions/README.md`
- `CLAUDE.md`
- `docs/hw/04 - Programming Model.md`
