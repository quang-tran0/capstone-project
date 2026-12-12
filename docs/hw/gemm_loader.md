---
tags: [hw, spec, gemm_loader]
---

# GEMM Loader

← [Hardware spec index](00%20-%20Hardware%20Index.md)

RTL: [`hw/rtl/axi/gemm_loader.sv`](../../hw/rtl/axi/gemm_loader.sv) · Tests: [`hw/testcases/gemm_loader/`](../../hw/testcases/gemm_loader/)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

`hw/rtl/axi/gemm_loader.sv`. The GEMM Loader is the AXI4-Stream slave of the accelerator. It receives the input stream of a job from the DMA and writes every beat to the place where the rest of the PL expects it.

**Problem.** The input stream of a job (table "Input stream, repeated `BATCH` times") is a plain sequence of beats, without packet headers or lengths. Whether a beat is a row scale, an $A$ operand, a column scale, a bias or a $B$ operand follows only from its position in the stream. The loader therefore counts the beats against the job dimensions (`DIM_K`, `DIM_MT`, `DIM_NT`, `BATCH`) and dispatches each of them as listed in table "Where the GEMM Loader writes each beat".

**Table: Where the GEMM Loader writes each beat**

| Beats | Count | Destination |
| --- | --- | --- |
| ROW $rt$, header | 4 | Row Table entry $rt$: 16 words \{5'b0, $s^{row}$, $m^{row}$\} |
| ROW $rt$, $A$ | $K$ | A Buffer, address $rt\cdot1536 + k$ |
| COL $ct$, header | 6 | B Tile Buffer write bank, addresses 1536 to 1541 (column fields and bias, read later by the GEMM Controller) |
| COL $ct$, $B$ | $K$ | B Tile Buffer write bank, address $k$; commit after the last beat |

The 6 COL header beats are stored in the unused words of the B Tile Buffer bank, next to the tile they belong to (I10). In this way, the column fields are double-buffered together with their tile: while the controller computes tile $ct$ with the fields of one bank, the loader may already receive COL packet $ct+1$ into the other.

## Position in the Design

Figure "GEMM Loader and its neighbors. Solid: data; dotted: control." shows the loader between the DMA and the two buffers. The Row Table, which holds the row fields, is part of the loader: it has 8 entries, one per row tile, of 16 row fields each. It is stored in distributed RAM and read by the GEMM Controller through `row_sel`.

> Figure omitted (GEMM Loader and its neighbors. Solid: data; dotted: control.); the TikZ source is in git history (`docs/draft/figures/`).

## Interface

Table "GEMM Loader ports" lists the ports of the loader.

**Table: GEMM Loader ports**

| Name | Dir. | Width | Description |
| --- | --- | --- | --- |
| `clk`, `rst_n` | in | 1 | Clock; synchronous active-low reset. |
| `start` | in | 1 | Start a job (from `CTRL.START`); the dimensions are taken here. |
| `dim_k`, `dim_mt`, `dim_nt`, `dim_batch` | in | 11, 4, 7, 4 | Job dimensions. |
| `busy` | out | 1 | Beats of the job still to come. |
| `proto_err` | out | 1 | `s_tlast` at a wrong place or missing (LD7); to `STATUS.PROTO_ERR`. |
| `s_tdata`, `s_tvalid`, `s_tready`, `s_tlast` | – | 128, 1, 1, 1 | AXI4-Stream slave. |
| `a_wr_en`, `a_wr_addr`, `a_wr_data` | out | 1, 14, 128 | A Buffer write port. |
| `b_wr_en`, `b_wr_addr`, `b_wr_data`, `b_commit` | out | 1, 11, 128, 1 | B Tile Buffer write side. |
| `b_bank_ready` | in | 1 | A bank is free. |
| `a_ready` | out | 1 | The ROW section of the current sub-job is loaded. |
| `a_release` | in | 1 | The controller is done with that A and its row fields. |
| `row_sel` | in | 3 | Row tile to read from the Row Table. |
| `row_m_row[i]`, `row_s_row[i]` | out | 20, 7 s | Row fields of row $i$ of tile `row_sel`. |

## Operation

A parser state machine (figure "GEMM Loader state machine") walks through the stream in the order of table "Input stream, repeated `BATCH` times", with counters for the header beat, $k$, the row tile, the column tile and the sub-job. The write ports are driven combinationally from the beat accepted in the same cycle. The four ROW header beats are collected into one 512-bit word, which is written to the Row Table together with the fourth beat. The loader controls the flow of the stream through `s_tready`, which is 1 in the ROW section, follows `b_bank_ready` in the COL section, and is 0 while the loader is idle or waits for `a_release`.

> Figure omitted (GEMM Loader state machine); the TikZ source is in git history (`docs/draft/figures/`).

**Sub-jobs.** When $\mathtt{BATCH} > 1$, a job consists of several sub-jobs, for example one per attention head, which all reuse the A Buffer and the Row Table. After the ROW section of a sub-job, the loader raises `a_ready`. The controller releases $A$ (`a_release`) once it has issued the last $A$ read and the last tile command of that sub-job. In the meantime, the loader continues to receive the COL packets of the sub-job, but it stalls the stream before the next ROW section until the release, so that the $A$ of a sub-job is never overwritten while it is still in use.

**End of transfer.** The PS sends a weight job as two MM2S transfers, first `in` and then the slice of the weight blob, and a batched job as a single transfer. Every transfer ends with `s_tlast`. The loader therefore requires `s_tlast` on the last beat of the job, allows it on the last beat of a ROW section, and reports it anywhere else as a protocol error. Errors are only reported: they never change the number of beats taken, so a malformed stream cannot put the loader out of step with the job.

**Timing example.** Figure "GEMM Loader phases of one weight job (not to scale)" shows one sub-job of a weight job with $\mathtt{MT} = 1$ and $\mathtt{NT} = 2$. The 4 header beats and the $K$ $A$ beats of the ROW packet come first; `a_ready` rises after the last $A$ beat, which also carries `s_tlast` (the end of `in`). The first COL packet follows and is committed with its last beat. In this example, the other bank still holds a tile that the controller is reading, so no bank is free: `b_bank_ready` and `s_tready` stay low until the controller releases it. The second COL packet is then taken, its last beat with `s_tlast`.

> Figure omitted (GEMM Loader phases of one weight job (not to scale)); the TikZ source is in git history (`docs/draft/figures/`).

## Functional Requirements

**Table: GEMM Loader functional requirements**

| ID | Requirement |
| --- | --- |
| LD1 | `rst_n` = 0: idle, `s_tready` = 0, `a_ready` = 0, `proto_err` = 0. |
| LD2 | `start` takes the dimensions; the job is exactly $\mathtt{BATCH}\cdot(\mathtt{MT}\cdot(4+K) + \mathtt{NT}\cdot(6+K))$ beats, after which `busy` falls. |
| LD3 | ROW packet $rt$: header to Row Table entry $rt$, beat $k$ to A Buffer address $rt\cdot1536 + k$. |
| LD4 | COL packet: header to bank addresses 1536 to 1541, beat $k$ to address $k$, commit with the last beat. |
| LD5 | `a_ready` = 1 from the end of a ROW section until `a_release`; the next ROW section is not taken before the release. |
| LD6 | COL beats are taken only while `b_bank_ready` = 1. |
| LD7 | `s_tlast` missing on the last beat of the job, or present anywhere except there and on the last beat of a ROW section, sets `proto_err` until the next `start`. |
| LD8 | Every beat is written once, in stream order; nothing is written without a taken beat. |

## Implementation Results

The loader uses 466 LUTs, 292 of which form the distributed RAM of the Row Table, and 444 flip-flops, without DSP slices, block RAM or UltraRAM. It meets the 200 MHz target with a worst setup slack of 0.999 ns; the critical path runs from `row_sel` through the Row Table to the row-field output (post-route reports in `hw/synth/reports/`). Test T15 checks requirements LD1 to LD8 (table "Test plan"). 
