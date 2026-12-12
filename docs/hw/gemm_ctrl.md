---
tags: [hw, spec, gemm_ctrl]
---

# GEMM Controller

← [Hardware spec index](00%20-%20Hardware%20Index.md)

RTL: [`hw/rtl/ctrl/gemm_ctrl.sv`](../../hw/rtl/ctrl/gemm_ctrl.sv) · Tests: [`hw/testcases/gemm_ctrl/`](../../hw/testcases/gemm_ctrl/)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

`hw/rtl/ctrl/gemm_ctrl.sv`. The GEMM Controller runs a job: it schedules the reads from the two buffers and issues the tile commands to the GEMM Tile.

**Problem.** A job consists of many tiles, but the GEMM Tile computes only one tile at a time. The controller runs the loops of [Tiling and On-chip Buffers](02%20-%20Architecture.md#tiling-and-on-chip-buffers): `BATCH` sub-jobs and, in each of them, the column tile $ct$ in the outer loop and the row tile $rt$ in the inner loop. For every pair $(ct, rt)$, it reads $K$ beats of $A$ and $B$ from the two buffers and gives the GEMM Tile one tile command with $K$ and the fields of the tile. It also returns the buffers to the loader as soon as they are no longer needed: the B bank after the last read of a column tile, and the A Buffer and the Row Table after the last read and the last command of a sub-job. The cycle-level control of the array, namely clearing, flushing and draining, stays in the GEMM Tile ([GEMM Tile](gemm_tile.md)), so the controller never drives `step_en` or `acc_clear`. The job ends when the Output Packer has sent its last beat.

## Position in the Design

Figure "GEMM Controller and its neighbors. Solid: data; dotted: control." shows the controller and its neighbors. The read data of the buffers goes directly to the GEMM Tile; the controller sees only the B side of it, in order to pick out the header beats.

> Figure omitted (GEMM Controller and its neighbors. Solid: data; dotted: control.); the TikZ source is in git history (`docs/draft/figures/`).

## Interface

Table "GEMM Controller ports" lists the ports of the controller.

**Table: GEMM Controller ports**

| Name | Dir. | Width | Description |
| --- | --- | --- | --- |
| `clk`, `rst_n` | in | 1 | Clock; synchronous active-low reset. |
| `start`, `dim_*` | in | 1, 11, 4, 7, 4 | Start a job with these dimensions; ignored while busy. |
| `busy`, `done` | out | 1 | Job running; one cycle with the last result beat (to `STATUS`). |
| `out_done` | in | 1 | Output Packer `done`. |
| `a_ready`, `a_release` | in, out | 1 | A of the sub-job loaded; released. |
| `row_sel`, `row_m_row[i]`, `row_s_row[i]` | out, in | 3, 20, 7 s | Row Table read. |
| `rd_req_valid`, `a_rd_req_ready`, `b_rd_req_ready` | out, in | 1 | Read request to both buffers; taken when both are ready. |
| `a_rd_addr`, `b_rd_addr`, `rd_tag_hdr` | out | 14, 11, 1 | Addresses; the tag marks a header beat. |
| `b_rd_valid`, `b_rd_data`, `b_rd_tag_hdr` | in | 1, 128, 1 | B read data and its tag. |
| `rd_ready` | out | 1 | Read data taken, to both buffers. |
| `b_tile_valid`, `b_release` | in, out | 1 | B bank full; released. |
| `cmd_*`, `in_valid`, `in_ready` | – | – | GEMM Tile command and beat handshake (table "GEMM Tile parameters and ports"). |

## Operation

The controller consists of two parts that run independently and meet only through the read pipelines of the buffers:

- **Read Side.** The read side waits for `a_ready` and a full B bank. It then reads the 6 header beats of the COL packet (bank words 1536 to 1541), followed by the $K$ beats of every row tile, at A address $rt\cdot1536 + k$ and B address $k$. Both buffers receive every request in the same cycle (the A Buffer reads address 0 for a header beat), so their identical 3-cycle pipelines move in lockstep and the two beats of a step leave together. With the last read of a column tile, the read side pulses `b_release`. Reads that have already been taken keep their bank (BF8), so the header of the next tile can be read at once.
- **Read Data.** The tag of a header beat steers it to the Column Fields register, which takes it immediately (`rd_ready` = 1). An operand beat goes to the GEMM Tile, with `in_valid` = `b_rd_valid` and `rd_ready` = `in_ready`.
- **Command Side.** The command side issues the tile commands in the same $(ct, rt)$ order once the header of $ct$ has arrived. `row_sel` = $rt$ reads the row fields from the Row Table, and the column fields come from the register. A single register is sufficient: the header of $ct+1$ leaves the pipeline only after the beats of tile $(ct, \mathtt{MT}-1)$, which the tile accepts only after the command of that tile, and the tile copies the fields with the command ([GEMM Tile](gemm_tile.md)).

`a_release` is given when both parts have finished the sub-job, that is, when the last read has been issued and the last command has been taken. The next sub-job starts when the loader raises `a_ready` again.

## Functional Requirements

**Table: GEMM Controller functional requirements**

| ID | Requirement |
| --- | --- |
| GC1 | `rst_n` = 0: idle, no read request, no command, no release, `busy` = 0. |
| GC2 | Per column tile: 6 header reads at bank words 1536 to 1541, then for each row tile $K$ reads, A address $rt\cdot1536 + k$ and B address $k$. A and B requests in the same cycle. |
| GC3 | One command per $(ct, rt)$, $ct$ outer, $rt$ inner, with $K$, the row fields of $rt$ and the column fields of $ct$. |
| GC4 | Header beats never reach the GEMM Tile; operand beats reach it in read order. |
| GC5 | `b_release` with the last read of each column tile; `a_release` after the last read and the last command of a sub-job; `BATCH` sub-jobs, each after its `a_ready`. |
| GC6 | `busy` from `start` to `out_done`; `done` = `busy` $\wedge$ `out_done`. |
| GC7 | Back-pressure on the input or the output stream changes timing only. |
| GC8 | Without stalls a tile command is taken every $K + 49$ cycles: the GEMM Tile never waits for the controller. |

## Implementation Results

The controller uses 135 LUTs and 816 flip-flops, 704 of which hold the column fields, without DSP slices, block RAM or UltraRAM. It meets the 200 MHz target with a worst setup slack of 2.431 ns (post-route reports in `hw/synth/reports/`).

Because the controller only makes sense together with the blocks it coordinates, it is tested in a harness of the real blocks around it: the GEMM Loader, the A Buffer, the B Tile Buffer, the GEMM Tile and the Output Packer (`hw/testcases/gemm_ctrl/`, test T18). A test sends the input stream of a random job and compares every result beat with Eq. (job) computed in SystemVerilog, except for overflowing elements, as in GT2. The tests cover one tile, several row and column tiles, `BATCH` up to 12, input and output duties of 30 % and 15 %, a reset in the middle of a job, $K = 1536$ and random jobs, and they check GC8 exactly: every tile command is taken $K + 49$ cycles after the previous one. Of 11 bugs injected into the controller, 8 are caught. The other 3 cannot change the behavior (removing `a_ready` from the command or the first read, or the tag from `in_valid`), because the stream order of the loader and the `in_ready` of the tile already guarantee these conditions; the RTL keeps them as safeguards. 
