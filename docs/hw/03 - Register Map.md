---
tags: [hw, spec, registers]
---

# Register Description

← [Hardware spec index](00%20-%20Hardware%20Index.md)

RTL: [`hw/rtl/axi/axil_regs.sv`](../../hw/rtl/axi/axil_regs.sv) · Tests: [`hw/testcases/axil_regs/`](../../hw/testcases/axil_regs/)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

This document defines the registers through which the software controls the accelerator. The registers are accessed through the AXI4-Lite slave of `tpu_top` at the base address `0xA000_0000`. All registers are 32 bits wide and word aligned, and the address is 6 bits wide. Reserved bits read as 0, and writes to them are ignored. The addresses of the operands and results in memory are not registers of `tpu_top`: the PS programs them directly into the `axi_dma`.

## Register Map

Table "Register map summary" summarizes the register map. The following sections describe each register and its fields.

**Table: Register map summary**

| Offset | Name | Access | Reset | Description |
| --- | --- | --- | --- | --- |
| `0x00` | `CTRL` | RW | `0x0000_0000` | Start, soft reset, interrupt enable |
| `0x04` | `STATUS` | RO/W1C | `0x0000_0000` | Busy, done, overflow, protocol error |
| `0x08` | `DIM_K` | RW | `0x0000_0000` | Inner dimension $K$ |
| `0x0C` | `DIM_MT` | RW | `0x0000_0000` | Row tiles $\lceil M/16\rceil$ |
| `0x10` | `DIM_NT` | RW | `0x0000_0000` | Column tiles $\lceil N/16\rceil$ |
| `0x14` | `BATCH` | RW | `0x0000_0000` | Sub-jobs in this job |
| `0x18` | `CYCLES` | RO | `0x0000_0000` | Cycles of the last job |
| `0x1C` | `VERSION` | RO | build ID | Build identifier |
| `0x20` | `OP` | RW | `0x0000_0000` | Job type: GEMM or one of the operators |
| `0x24` | `OP_LEN` | RW | `0x0000_0000` | Row length of an operator job |
| `0x28` | `OP_ROWS` | RW | `0x0000_0000` | Rows of an operator job |

The dimension registers and the operator registers can be written only while `STATUS.BUSY` = 0, so that a running job always sees consistent dimensions. Every access receives an OKAY response; unmapped addresses read as 0 and ignore writes. The registers are implemented by `axil_regs` ([AXI4-Lite Registers](axil_regs.md)).

## CTRL – Control Register (`0x00`)

The control register starts a job, aborts it, and enables the interrupt.

| Bits | Field | Access | Reset | Description |
| --- | --- | --- | --- | --- |
| 31:3 | – | RO | 0 | Reserved. |
| 2 | `IRQ_EN` | RW | 0 | 1 = drive `irq` while `STATUS.DONE` = 1. |
| 1 | `SOFT_RESET` | RW | 0 | Write 1 to abort the job and reset the datapath. Self-clearing. |
| 0 | `START` | RW | 0 | Write 1 to start a job with the current dimension registers (`OP` = 0) or operator registers (`OP` = 1..4). Ignored while busy or when `OP` is reserved. Self-clearing. |

## STATUS – Status Register (`0x04`)

The status register reports whether a job is running and whether it has completed, and records the errors detected during the job. The event flags are sticky and are cleared by writing 1.

| Bits | Field | Access | Reset | Description |
| --- | --- | --- | --- | --- |
| 31:4 | – | RO | 0 | Reserved. |
| 3 | `PROTO_ERR` | W1C | 0 | `s_axis_tlast` was not where the job dimensions put it. |
| 2 | `OVERFLOW` | W1C | 0 | A result did not fit 32 bits (GEMM, LAYERNORM), or no scale fits a row (QUANT). |
| 1 | `DONE` | W1C | 0 | The last job has completed. `irq` = `DONE` $\wedge$ `CTRL.IRQ_EN`. |
| 0 | `BUSY` | RO | 0 | A job is running. |

## DIM_K – Inner Dimension (`0x08`)

This register holds the inner dimension $K$ of the matrix product, which is the number of beats per row tile and per column tile.

| Bits | Field | Access | Reset | Description |
| --- | --- | --- | --- | --- |
| 31:11 | – | RO | 0 | Reserved. |
| 10:0 | `K` | RW | 0 | $K$, 1..1536. $K \le 1536$ guarantees no accumulator overflow. |

## DIM_MT, DIM_NT, BATCH – Job Size (`0x0C`–`0x14`)

These three registers give the number of row tiles, the number of column tiles and the number of sub-jobs of a job. Each holds a single field in its low-order bits.

| Bits | Field | Access | Reset | Description |
| --- | --- | --- | --- | --- |
| 3:0 | `DIM_MT.MT` | RW | 0 | Row tiles, 1..8 ($M \le 128$). |
| 6:0 | `DIM_NT.NT` | RW | 0 | Column tiles, 1..96 ($N \le 1536$). |
| 3:0 | `BATCH.BATCH` | RW | 0 | Sub-jobs streamed back to back, 1..12 (12 for the per-head score and context jobs). |

All other bits of these registers are reserved.

## CYCLES and VERSION (`0x18`, `0x1C`)

`CYCLES` counts the `clk` cycles from `CTRL.START` to `STATUS.DONE` of the last job and holds its value until the next start. It allows the software to measure the duration of every job on the board without an external timer. `VERSION` is the `VERSION` parameter of `tpu_top`, set when the bitstream is built; `0x0002_0000` by default since the Operator Engine was added (`0x0001_0000` before; TBD: format).

## OP, OP_LEN, OP_ROWS – Operator Job (`0x20`–`0x28`)

These registers select the job type and give the size of an operator job ([Operator Engine](op_engine.md)). With `OP` = 0 (the reset value) every job is a GEMM job, as before, and the other two registers are ignored.

| Bits | Field | Access | Reset | Description |
| --- | --- | --- | --- | --- |
| 2:0 | `OP.OP` | RW | 0 | 0 GEMM, 1 QUANT, 2 LAYERNORM, 3 SOFTMAX, 4 GELU; 5–7 reserved (`START` is ignored). |
| 10:0 | `OP_LEN.LEN` | RW | 0 | Row length $L$: 1..1536 (QUANT, SOFTMAX, GELU), 1..384 (LAYERNORM). |
| 15:0 | `OP_ROWS.ROWS` | RW | 0 | Rows $R$, 1..65535. |

All other bits of these registers are reserved. 
