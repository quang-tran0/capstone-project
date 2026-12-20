---
tags: [hw, spec, programming]
---

# Programming Guide

← [Hardware spec index](00%20-%20Hardware%20Index.md)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

> Status (2026-12-14, [decision 0010](../decisions/0010-q7-bare-metal-pynq-open.md)): the software of this phase is the bare-metal C runner in `sw/` (see `sw/README.md`), not Python with PYNQ. The Python/PYNQ flow below is the plan of the former specification; phase 2 plans to use PYNQ for the application ([decision 0014](../decisions/0014-phase2-software-on-pynq.md)), so it is the starting point of the phase-2 software; the register sequence, the stream format and the buffer layout still hold for the runner.

This document describes how the software on the PS, written in Python with PYNQ on Kria Ubuntu, drives the accelerator. The work falls into three phases: an offline preparation of the weights, done once on a PC; an initialization, done once when the application starts; and the execution of jobs, repeated for every sentence. The chapter ends with the complete flow of one sentence through the PS and the PL.

## Offline Preparation

The offline preparation is done once, on a PC, with the golden model in `model/golden/`. Its purpose is to put the weights in the exact form in which the PL consumes them, so that no reformatting is needed at run time:

1. Quantize every weight matrix per output channel (`quantize_weight`).
2. Build the *weight blob*: for every layer, the COL packets of table "Input stream, repeated `BATCH` times" (column scales, bias, $B$ beats) ready to stream, so a weight job is one zero-copy MM2S transfer. Layer $l$ starts at $l\cdot\mathtt{0x20\_0000}$ (table "Weight blob layout per layer").
3. Keep embedding tables, LayerNorm constants and lookup tables in ordinary PS memory; the PL never reads them.

**Table: Weight blob layout per layer**

| Offset in layer | Product | Col. tiles × beats | Size (B) |
| --- | --- | --- | --- |
| `0x00_0000` | QKV ($W_q$, $W_k$, $W_v$ along $N$) | $72\times390$ | 449,280 |
| `0x07_0000` | Attention output dense | $24\times390$ | 149,760 |
| `0x0A_0000` | FFN1 | $96\times390$ | 599,040 |
| `0x14_0000` | FFN2 | $24\times1542$ | 592,128 |

Table "Weight blob layout per layer" shows the layout of one layer in the weight blob. Each layer uses 1,790,208 bytes, or 21.48 MB for the 12 layers; 24 MiB are reserved for the blob.

## Initialization

When the application starts, the software prepares the hardware and the memory buffers once:

1. Load the overlay; map `tpu_top` (`0xA000_0000`) and `axi_dma` (`0xA001_0000`).
2. Allocate with `pynq.allocate` (CMA, physically contiguous): the weight blob (24 MiB), `in` (512 KiB) and `out` (1 MiB); 25.5 MiB in total. Allocate once at start-up.
3. Read `VERSION`; write `CTRL.SOFT_RESET` = 1; set `CTRL.IRQ_EN` if interrupts are used.

## Running One Job

Every matrix product of the model is executed as one job ([The GEMM Job](02%20-%20Architecture.md#the-gemm-job)). The software runs a job in five steps:

1. Quantize the Q.16 input per token on the PS and write the ROW packets (row fields of table "Job fields per matrix product" and $A$ beats) into `in`. For batched score/context jobs, write ROW then COL packets head by head into `in`.
2. Write `DIM_K`, `DIM_MT`, `DIM_NT`, `BATCH`; then `CTRL.START` = 1.
3. Start the S2MM transfer into `out`; start the MM2S transfers: `in`, then for a weight job the slice of the weight blob.
4. Wait for the DMA and for `STATUS.DONE`; write 1 to clear it. Check `STATUS.OVERFLOW` and `STATUS.PROTO_ERR`.
5. Read the Q.16 results from `out` in the output order of [Stream Format](02%20-%20Architecture.md#stream-format) and drop padded rows and columns.

An encoder layer consists of 6 jobs (QKV, score, context, attention dense, FFN1 and FFN2), so one sentence requires 72 jobs.

## One Sentence End to End

> Figure omitted (MVP flow for one sentence (PL jobs shaded)); the TikZ source is in git history (`docs/draft/figures/`).

Figure "MVP flow for one sentence (PL jobs shaded)" shows the processing of one sentence, with the PL jobs shaded. Each encoder layer issues six jobs: QKV Projection (one job with $W_q$, $W_k$, $W_v$ concatenated, $N = 1152$), Attention Scores and Attention Context (the 12 heads batched in one job each, $\mathtt{BATCH} = 12$), Attention Output, FFN 1 and FFN 2. Between jobs the PS quantizes the Q.16 results to INT8 codes: the hidden state and the LayerNorm outputs per token, $Q$ and $K$ per token, $V$ per channel, the softmax probabilities $P$, the context and the GELU output. The embedding step includes the first LayerNorm.

The operators on the PS (quantization, softmax, LayerNorm and GELU) dominate the latency of the MVP ([Performance Budget](02%20-%20Architecture.md#performance-budget)). To meet the end-to-end target of 500 ms, they are written in C and called from Python, while the NumPy implementation remains the bit-exact reference. 
