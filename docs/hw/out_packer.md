---
tags: [hw, spec, out_packer]
---

# Output Packer

← [Hardware spec index](00%20-%20Hardware%20Index.md)

RTL: [`hw/rtl/axi/out_packer.sv`](../../hw/rtl/axi/out_packer.sv) · Tests: [`hw/testcases/out_packer/`](../../hw/testcases/out_packer/)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

`hw/rtl/axi/out_packer.sv`. The Output Packer is the AXI4-Stream master of the accelerator. It sends the results of a job to the S2MM channel of the DMA.

**Problem.** The GEMM Tile and the output stream work at different granularities. The tile delivers one result row per handshake, 16 Q.16 values or 512 bits, and drains a whole tile as 16 rows in 16 cycles. The stream, in contrast, carries 128 bits per beat, so every row becomes 4 beats and a tile needs 64 cycles to leave. The packer converts rows into beats, finds the last beat of the job for `tlast`, and tells the controller when that beat has been taken. It must do so without letting the narrower stream slow down the tile.

## Position in the Design

Figure "Output Packer structure. Solid: data; dotted: control." shows the packer between the GEMM Tile and the DMA. Its row input is connected to the `out_*` ports of the GEMM Tile; `done` goes to the GEMM Controller and `overflow` to `STATUS.OVERFLOW`.

> Figure omitted (Output Packer structure. Solid: data; dotted: control.); the TikZ source is in git history (`docs/draft/figures/`).

## Interface

Table "Output Packer parameters and ports" lists the parameters and ports of the packer.

**Table: Output Packer parameters and ports**

| Name | Dir. | Width | Description |
| --- | --- | --- | --- |
| `N`, `FIFO_ROWS` | – | – | Values per row, 16; Output FIFO depth in rows, 16. |
| `clk`, `rst_n` | in | 1 | Clock; synchronous active-low reset. |
| `start` | in | 1 | Start a job; the dimensions are taken here. Ignored while busy. |
| `dim_mt`, `dim_nt`, `dim_batch` | in | 4, 7, 4 | Job dimensions. |
| `busy` | out | 1 | The last beat of the job has not been taken yet. |
| `done` | out | 1 | One cycle: the beat with `m_tlast` is taken. |
| `overflow` | out | 1 | One cycle: a row with an overflow bit was taken. |
| `in_valid`, `in_ready` | in, out | 1 | Row handshake (GEMM Tile `out_valid`, `out_ready`). |
| `in_data[j]`, `in_overflow[j]` | in | 32 s, 1 | Value $j$ of the row and its overflow flag. |
| `in_last` | in | 1 | Last row of a tile (GEMM Tile `out_last`). |
| `m_tdata`, `m_tvalid`, `m_tready`, `m_tlast` | – | 128, 1, 1, 1 | AXI4-Stream master. |

## Operation

The packer consists of the three parts shown in figure "Output Packer structure. Solid: data; dotted: control.":

- **Output FIFO.** A `sync_fifo` ([Synchronous FIFO](sync_fifo.md)) of 16 words of 513 bits, each holding one row and its `tlast` flag. A row is written in the cycle in which it is accepted. Since `in_ready` = $\neg$`full`, a full FIFO stops the GEMM Tile.
- **Beat Select.** A beat counter selects one quarter of the oldest row for `m_tdata`, and `m_tvalid` = $\neg$`empty`. The counter advances on every accepted beat, and the row leaves the FIFO with its fourth beat. Beat $b$ of a row holds the values $4b$ to $4b+3$, with value $4b$ in bits 31:0. Rows leave in the order in which they come out of the tile, which is the output order of [Stream Format](02%20-%20Architecture.md#stream-format).
- **Tile Counter.** At `start`, the packer stores the number of tiles of the job, $\mathtt{BATCH}\cdot\mathtt{NT}\cdot\mathtt{MT}$ (at most 9,216), and counts the rows with `in_last` = 1. The row that ends the last tile is stored with the `tlast` flag, and `m_tlast` is this flag on its fourth beat.

**Throughput.** The key design choice of the packer is to buffer whole rows rather than beats. A FIFO of beats placed behind a row-to-beat converter would accept only one row every 4 cycles. It would stretch the drain of every tile by about 48 cycles and increase the tile period from $K + 49$ to about $K + 70$ cycles; a first version built in this way indeed needed 134 instead of 113 cycles per tile at $K = 64$. Because the FIFO stores whole rows, it accepts one row per cycle while it has room, and the drain keeps its 16 cycles. The 64 beats of a tile then leave while the next tile streams through the array. Since the tile period $K + 49$ is at least 81 cycles, more than the 64 cycles the beats need, the stream never slows the tile down unless the DMA itself pauses.

## Functional Requirements

**Table: Output Packer functional requirements**

| ID | Requirement |
| --- | --- |
| OP1 | `rst_n` = 0: no job, `busy` = 0, the FIFO and the row register are empty (`m_tvalid` = 0, `in_ready` = 1); no beat of an interrupted job comes out. |
| OP2 | A taken row becomes 4 beats, beat $b$ = values $4b..4b+3$, value $4b$ in bits 31:0. |
| OP3 | Beats leave in row order; none is lost, repeated or reordered under back-pressure on either side. |
| OP4 | `m_tlast` = 1 only on the fourth beat of the last row of tile $\mathtt{BATCH}\cdot\mathtt{NT}\cdot\mathtt{MT}$ of the job. |
| OP5 | `done` = `m_tvalid` $\wedge$ `m_tready` $\wedge$ `m_tlast`; `busy` falls after it. |
| OP6 | `overflow` pulses one cycle after a row with any `in_overflow` bit is taken. |
| OP7 | A row per cycle is taken while the FIFO has room (16 rows); with rows stored and `m_tready` = 1, one beat per cycle. |

## Implementation Results

The packer uses 536 LUTs, 296 of which form the distributed RAM of the Output FIFO, and 51 flip-flops, without DSP slices, block RAM or UltraRAM. It meets the 200 MHz target with a worst setup slack of 1.501 ns (post-route reports in `hw/synth/reports/`).

Test T15 drives rows with random values, overflow bits and `in_valid`, accepts the stream with a random `m_tready`, and checks every beat, `m_tlast`, `done`, `busy` and `overflow` against a model of the rows taken. It covers a reset in the middle of a job, 16 rows taken in 16 cycles while the stream is stopped, a sustained rate of one beat per cycle, a `m_tready` duty of 10 %, random job sizes back to back, and the largest job of 9,216 tiles. 
