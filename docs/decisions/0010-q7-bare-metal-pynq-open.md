# 0010. Requirement Q7 is bare-metal C; PYNQ is not a requirement of this phase

- Date: 2026-12-14
- Status: Accepted (phase 1); the phase-2 question below is superseded by 0014 (PYNQ in phase 2)
- Decided by: the team

## Context

The former design specification (rev 0.2, commit `2323252`, 2026-12-04) set requirement Q7 as
"PS software on Kria Ubuntu with PYNQ (overlay, `pynq.lib.dma`, `pynq.allocate`)". The requirement
came from the team, not from the faculty. The software actually built and measured in this phase
is the bare-metal C runner in `sw/`, loaded over JTAG. Until now the report listed Q7 as "not met
as specified, moved to phase 2" and repeated the PYNQ plan in five chapters.

## Decision

- Q7 now reads: PS software in C, bare metal (without an operating system) on the Cortex-A53. The
  runner meets it.
- PYNQ is not a requirement of this phase. The report no longer describes PYNQ as the planned or
  replaced platform.
- Whether phase 2 moves the software under Linux (Kria Ubuntu), with or without PYNQ, is open. The
  report lists it as work package 4 "Software under Linux (to be decided)" of the phase-2 plan.

## Reasons

- The team decides its own requirements. The bare-metal runner is the platform the project was
  built, verified and measured on.
- Reporting an unmet requirement that the team no longer wants in this phase made the report say
  "not met" for a choice, not for a shortfall.

## For the phase-2 decision (to be weighed by the team)

What Linux with PYNQ would bring:

- Booting from the SD card and copying files over Ethernet/SSH, instead of loading the
  126 MB model image over JTAG in about 3.5 minutes at every power-on. Decision 0004 (U-Boot
  and TFTP) also removes the JTAG load while keeping the runner.
- The four Cortex-A53 cores through ordinary threads. Work package 2 wants the rows of a sentence
  spread over the four cores; on bare metal this needs the other cores started and synchronised by
  hand.
- Python on the board: the tokenizer, NumPy, a Jupyter notebook for a demonstration, and a RAG
  application next to a vector store or a language model, without the host PC.
- Ready drivers: `pynq.allocate` for physically contiguous buffers and `pynq.lib.dma` for the AXI
  DMA. The DMA is already in simple mode, which the PYNQ driver needs (`docs/hw/01 - Interface.md`).

What it would cost:

- Overhead per job. A sentence runs 72 GEMM jobs (6 per layer, 12 layers). Each Python call, DMA
  start and wait under Linux adds time that the runner does not have; the amount is not measured
  yet and must be before deciding.
- Steadier timing is lost. The board timings repeat to within 0.1 ms today (report, section
  "Comparison with General-Purpose Processors"); under Linux the scheduler and interrupts add
  variation, which matters for the latency figures of a paper.
- The integer operators must stay in C to stay fast and bit-exact. They would be built as a shared
  library called from Python (ctypes or cffi); Python itself is too slow for them.
- Set-up work: a Kria Ubuntu or PYNQ image for the KV260 that matches the Vivado version of the
  block design, an overlay (bitstream plus hardware handoff), CMA large enough for the job buffers,
  and the cache handling that the runner does by hand (clean before a job, invalidate after).
- A third option is Linux without PYNQ: the C runner under Linux with a DMA driver (for example a
  user-space I/O driver and a contiguous buffer). It keeps C and gains Linux, but writes the driver
  layer that PYNQ would provide.

Suggested first step: measure the cost of one small job and of one sentence under PYNQ against
the runner, then decide with a new record.

## Consequences

- Report: Q7 in the requirement table (chapter 1) and its status "met" (chapter 6); the PYNQ plan
  removed from chapters 1, 2, 4 and 5; the limitation "Software platform" replaced by "Loading the
  board" (chapter 7); work package 4 and milestone M3 of phase 2 reworded.
- `CLAUDE.md` and `docs/hw/04 - Programming Model.md` (status note) updated.

## Affected files

- `docs/report/sections/01-introduction.tex`, `02-background.tex`, `04-system-design.tex`,
  `05-implementation.tex`, `06-evaluation.tex`, `07-conclusion.tex`
- `CLAUDE.md`
- `docs/hw/04 - Programming Model.md`
