---
tags: [hw, spec, gemm_tile]
---

# GEMM Tile

← [Hardware spec index](00%20-%20Hardware%20Index.md)

RTL: [`hw/rtl/gemm/gemm_tile.sv`](../../hw/rtl/gemm/gemm_tile.sv) · Tests: [`hw/testcases/gemm_tile/`](../../hw/testcases/gemm_tile/)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

`hw/rtl/gemm/gemm_tile.sv`. The GEMM Tile is the complete matrix-multiplication engine of the accelerator. It combines the blocks presented so far, namely the Skew Buffers, the Systolic Array, the Array Drain and 16 Rescale Units, and adds the sequencer that coordinates them.

**Function.** The GEMM Tile computes one $16\times16$ output tile of a job (Eq. (job)). From $K$ beats of $A$ and $K$ beats of $B$, it returns 16 rows of 16 Q.16 values $C_{ij}$. Encapsulating the whole tile computation in one block simplifies the design of the GEMM Controller: the controller only issues one command per tile and supplies the operand beats, while the GEMM Tile itself handles every cycle-level detail, such as clearing, stepping, flushing and draining the array.

## Position in the Design

Figure "GEMM Tile in the PL. Solid: data; dotted: control." shows the GEMM Tile in the programmable logic. It receives tile commands from the GEMM Controller, operand beats from the A Buffer and the B Tile Buffer, and hands its result rows to the Output Packer. A tile command carries $K$ together with the scale fields of the tile: the row fields of its 16 rows and the column fields and biases of its 16 columns (table "Job fields per matrix product").

> Figure omitted (GEMM Tile in the PL. Solid: data; dotted: control.); the TikZ source is in git history (`docs/draft/figures/`).

## Interface

The GEMM Tile exposes three independent valid/ready interfaces, for commands, operand beats and result rows, listed in table "GEMM Tile parameters and ports". Each side can therefore pause without any knowledge of the internal timing of the tile.

**Table: GEMM Tile parameters and ports**

| Name | Dir. | Width | Description |
| --- | --- | --- | --- |
| `N` | – | – | Array size: 16. |
| `K_MAX` | – | – | Largest $K$: 1536 (FFN2). |
| `clk`, `rst_n` | in | 1 | Clock; synchronous active-low reset. |
| `cmd_valid`, `cmd_ready` | in, out | 1 | Tile command handshake. |
| `cmd_k` | in | 11 | Number of beats $K$, 0 to `K_MAX`. |
| `cmd_m_row`, `cmd_s_row` | in | 20, 7 s | Row fields of the 16 rows of the tile. |
| `cmd_m_col`, `cmd_n_col`, `cmd_bias` | in | 7, 5, 32 s | Column fields and biases of the 16 columns. |
| `in_valid`, `in_ready` | in, out | 1 | Operand beat handshake. |
| `in_a`, `in_b` | in | $16\times8$ s | One $A$ beat and one $B$ beat, taken together. |
| `out_valid`, `out_ready` | out, in | 1 | Result row handshake. |
| `out_data` | out | $16\times32$ s | One result row in Q.16. |
| `out_overflow` | out | 16 | Rescale overflow per element. |
| `out_row`, `out_last` | out | 4, 1 | Row index; last row of the tile. |
| `busy` | out | 1 | A tile is being computed or drained. |

## Internal Architecture

Figure "GEMM Tile structure. Solid: data; dotted: control; "start, busy" is one connection between the sequencer and the drain. Grey boxes with a clock mark are registers; /$n$ is a bus width, $16\times8$ = 16 lanes of 8 bits." presents the internal architecture of the GEMM Tile. Its components are described below.

> Figure omitted (GEMM Tile structure. Solid: data; dotted: control; "start, busy" is one connection between the sequencer and the drain. Grey boxes with a clock mark are registers; /$n$ is a bus width, $16\times8$ = 16 lanes of 8 bits.); the TikZ source is in git history (`docs/draft/figures/`).

**Sequencer.** The sequencer is the control unit of the GEMM Tile. Its responsibilities include:

- accepting tile commands and running the phases of table "GEMM Tile sequencer phases, no stalls";
- driving `step_en` and `acc_clear` of the array and the Skew Buffers, and starting the Array Drain;
- stalling the array whenever no operand beat is available.

All control outputs come directly from registers. Because `step_en` and `acc_clear` each drive 256 PEs, they are replicated by the synthesis tool to limit the fan-out of each copy.

**Beat registers.** Each accepted operand beat is first stored in a register. Since lane 0 of each Skew Buffer is a direct connection, this register ensures that every input of the array is driven from a flip-flop, which shortens the critical paths.

**Skew Buffers, Systolic Array and Array Drain.** These blocks are used as described in [Skew Buffer](skew_buffer.md), [Systolic Array](systolic_array.md), [Array Drain](array_drain.md): $A$ enters the array from the left, $B$ from the top, and the results are read out row by row.

**Field registers.** The scale fields are stored in two copies. The *command copy* is written when a command is accepted, and the *drain copy* is loaded from it when the drain of that tile begins. This allows the next tile to stream into the array while the previous one is still being drained, and guarantees that every row is rescaled with the fields of its own tile.

**Rescale Units.** Sixteen units, one per column, convert each drained row into Q.16 ([Rescale Unit](rescale_unit.md)). The row index and the last-row flag travel with the row as side information.

## Operation

Without stalls, one tile passes through the phases of table "GEMM Tile sequencer phases, no stalls". The next command is accepted in the last cycle of the drain, so consecutive tiles follow each other every $K + 49$ cycles. The first result row leaves the GEMM Tile $K + 41$ cycles after its command, while the next tile is already streaming into the array.

**Table: GEMM Tile sequencer phases, no stalls**

| Phase | Cycles | Description |
| --- | --- | --- |
| Clear | 1 | All accumulators are reset. |
| Stream | $K$ | One $A$ beat and one $B$ beat are accepted per cycle; the array steps one cycle later. |
| Flush | 30 | Invalid beats are fed in until the last PE has added its last term. |
| Start | 1 | The drain is started and the drain copy of the fields is written. |
| Drain | 16 | The drain reads rows 0 to 15 while the array holds. |
| Accept | 1 | The next command is accepted. |
| **Tile period** | $\mathbf{K + 49}$ |  |

For the loop order of [Tiling and On-chip Buffers](02%20-%20Architecture.md#tiling-and-on-chip-buffers), the GEMM Controller issues one command per pair of column tile and row tile. Rows and columns that are missing at the edge of a job are padded with zero codes and zero fields ([Stream Format](02%20-%20Architecture.md#stream-format)), and the processor discards their results. For example, a tile of the QKV projection in layer 0 has $K = 384$: a new tile starts every 433 cycles, and its 16 result rows are output from cycle 425 after its command.

## Functional Requirements

**Table: GEMM Tile functional requirements**

| ID | Requirement |
| --- | --- |
| GT1 | Reset returns the tile to idle; no row of an interrupted tile is output. |
| GT2 | The result rows of a tile equal Eq. (job) bit for bit (except elements flagged as overflow), in order 0 to 15, with the last-row flag on row 15. |
| GT3 | A command is accepted when idle or in the last drain cycle; the tile then runs the clear, stream, flush and drain phases. |
| GT4 | Without stalls, the tile period is $K + 49$ cycles and the first row is available $K + 41$ cycles after the command. |
| GT5 | A missing operand beat stalls the array without changing any result. |
| GT6 | Back-pressure at the output stops the Rescale Units and the drain; a following tile still streams and flushes, and waits before its drain. |
| GT7 | Every row is rescaled with the fields of its own tile, even when the next command has already been accepted. |
| GT8 | Every $K$ from 0 to 1536 is supported with any INT8 codes. |

## Implementation Results

The GEMM Tile uses 304 DSP48E2 slices (256 for the PEs and 48 for the Rescale Units), 12,777 LUTs and 11,234 flip-flops, without block RAM or UltraRAM. It meets the 200 MHz target with a worst setup slack of 0.343 ns (post-route reports in `hw/synth/reports/`). Besides random tiles, test T14 runs 16 real MiniLM tiles of every job type (Q, K, V, attention score, context, attention output, FFN1 and FFN2, with $K$ from 14 to 1536), exported from the golden model: all 256 result rows match the golden model bit for bit. 
