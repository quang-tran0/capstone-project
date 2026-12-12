---
tags: [hw, spec, axil_regs]
---

# AXI4-Lite Registers

← [Hardware spec index](00%20-%20Hardware%20Index.md)

RTL: [`hw/rtl/axi/axil_regs.sv`](../../hw/rtl/axi/axil_regs.sv) · Tests: [`hw/testcases/axil_regs/`](../../hw/testcases/axil_regs/)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

`hw/rtl/axi/axil_regs.sv`. The AXI4-Lite Registers block is the AXI4-Lite slave of the TPU top, and the only path through which the software controls the accelerator.

**Function.** The block holds the registers of [Register Description](03%20-%20Register%20Map.md). It passes the job dimensions and the one-cycle `start` and `soft_reset` pulses to the datapath, collects the status events reported by the datapath, counts `CYCLES` and drives `irq`.

## Interface

Table "AXI4-Lite Registers ports" lists the parameter and the ports of the block.

**Table: AXI4-Lite Registers ports**

| Name | Dir. | Width | Description |
| --- | --- | --- | --- |
| `VERSION` | – | 32 | Value of `VERSION`. |
| `clk`, `rst_n` | in | 1 | Clock; synchronous active-low reset. |
| `s_axil_*` | – | – | AXI4-Lite slave, 6-bit address, 32-bit data (table "Port list"). |
| `start`, `soft_reset` | out | 1 | One cycle after `CTRL.START` / `CTRL.SOFT_RESET` is written. |
| `dim_k`, `dim_mt`, `dim_nt`, `dim_batch` | out | 11, 4, 7, 4 | Job dimensions. |
| `busy` | in | 1 | GEMM Controller `busy`, read as `STATUS.BUSY`. |
| `done`, `overflow` | in | 1 | One-cycle events: GEMM Controller `done`, Output Packer `overflow`. |
| `proto_err` | in | 1 | GEMM Loader `proto_err` (a level until the next start). |
| `irq` | out | 1 | `STATUS.DONE` $\wedge$ `CTRL.IRQ_EN`. |

## Operation

The block handles one write and one read at a time. The write address and the write data are held in two registers, each of which accepts a new value whenever it is empty, so they may arrive in either order. The write is carried out in the cycle in which both are present, and the response follows one cycle later. A read address is accepted while no read response is pending, and the read data is registered from it.

Within a register, `wstrb` selects the bytes that are written; `START` and `SOFT_RESET` act when byte 0 is written. `STATUS.PROTO_ERR` is set on the rising edge of `proto_err`, so a flag cleared by the PS stays clear while the loader still holds its error. When a flag is set and cleared in the same cycle, the set wins and the flag stays set. `CYCLES` is set to 1 by the `start` pulse and counts while `busy` = 1, so it holds the length of the last job, from `CTRL.START` to the last result beat.

## Functional Requirements

**Table: AXI4-Lite Registers functional requirements**

| ID | Requirement |
| --- | --- |
| AX1 | `rst_n` = 0: all registers at their reset values, no response pending, no pulse. |
| AX2 | Dimension registers keep their field; reserved bits read 0; `wstrb` selects the bytes; unmapped addresses read 0 and ignore writes; RO registers ignore writes. |
| AX3 | Dimension registers are not written while `busy` = 1. |
| AX4 | `START` and `SOFT_RESET` give one-cycle pulses and read 0; `START` is ignored while `busy` = 1. |
| AX5 | `irq` = `STATUS.DONE` $\wedge$ `CTRL.IRQ_EN`. |
| AX6 | `DONE`, `OVERFLOW` set by their pulses, `PROTO_ERR` by a rising edge of `proto_err`; writing 1 clears, writing 0 keeps; set wins over clear. |
| AX7 | `CYCLES` counts the cycles from the `start` pulse to the end of `busy` and then holds. |
| AX8 | Address and data in either order, any delay on `bready` and `rready`; every response OKAY. |

## Implementation Results

The block uses 75 LUTs and 118 flip-flops, without DSP slices, block RAM or UltraRAM, and meets the 200 MHz target with a worst setup slack of 3.056 ns (post-route reports in `hw/synth/reports/`).

The tests in `hw/testcases/axil_regs/` (T19) cover requirements AX1 to AX8 with an AXI4-Lite master that varies the order and the delay of every channel, followed by a random sequence of writes and reads checked against a register model. All 10 injected bugs are caught: `START` accepted while busy, a dimension write while busy, clear winning over set, a level-set `PROTO_ERR`, `irq` without `IRQ_EN`, `wstrb` ignored, a field too narrow, a response before the data, `CYCLES` off by one, and a soft reset held instead of pulsed. 
