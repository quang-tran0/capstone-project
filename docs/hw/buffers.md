---
tags: [hw, spec, buffers]
---

# A Buffer and B Tile Buffer

← [Hardware spec index](00%20-%20Hardware%20Index.md)

RTL: [`hw/rtl/mem/a_buffer.sv`](../../hw/rtl/mem/a_buffer.sv), [`hw/rtl/mem/b_tile_buffer.sv`](../../hw/rtl/mem/b_tile_buffer.sv) · Tests: [`hw/testcases/a_buffer/`](../../hw/testcases/a_buffer/), [`hw/testcases/b_tile_buffer/`](../../hw/testcases/b_tile_buffer/)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

`hw/rtl/mem/a_buffer.sv`, `hw/rtl/mem/b_tile_buffer.sv`. The A Buffer and the B Tile Buffer hold the operands of a job on chip, between the input stream and the GEMM Tile. They are presented together because they share the same memory organization and the same read port.

**Problem.** The loop order of [Tiling and On-chip Buffers](02%20-%20Architecture.md#tiling-and-on-chip-buffers), with the column tile in the outer loop and the row tile in the inner loop, uses the two operands in different ways, so each needs a different kind of buffer:

- Every row tile of $A$ is used again for every column tile. The **A Buffer** therefore keeps the *whole* $A$ of a job on chip: up to $L = 128$ rows, that is, 8 row tiles of up to 1536 beats, or about 192 KB.
- A column tile of $B$ is used once for all row tiles and is then never needed again. The **B Tile Buffer** therefore keeps only *one* tile (up to 1536 beats, 24 KB), together with the next tile, which is loaded in the meantime (ping-pong). The whole $B$ of a layer, up to $384\times1536$ bytes, would not fit on chip, and it does not need to.

In both buffers, a word is one 128-bit beat of 16 INT8 codes, with byte 0 in lane 0 ([Stream Format](02%20-%20Architecture.md#stream-format)). Beat $k$ of row tile $rt$ is stored at address $rt\cdot1536 + k$ of the A Buffer, and beat $k$ of a $B$ tile at address $k$ of its bank.

## Position in the Design

Figure "A Buffer and B Tile Buffer in the PL. Solid: data; dotted: control." shows both buffers in the PL. The GEMM Loader writes them from the input stream, the GEMM Controller issues the read requests, and the GEMM Tile takes the beats that are read. Table "A Buffer and B Tile Buffer connections" lists the connections in detail.

> Figure omitted (A Buffer and B Tile Buffer in the PL. Solid: data; dotted: control.); the TikZ source is in git history (`docs/draft/figures/`).

**Table: A Buffer and B Tile Buffer connections**

| Port | Connected to |
| --- | --- |
| `wr_*`, `wr_commit`, `wr_bank_ready` | GEMM Loader (ROW packets to the A Buffer, COL packets to the B Tile Buffer); `tready` of the stream is low while no bank is free |
| `rd_req_*`, `rd_release`, `rd_tile_valid` | GEMM Controller |
| `rd_valid`, `rd_data` | GEMM Tile `in_valid`, `in_a` / `in_b`; the controller reads both buffers in the same cycles, so their beats arrive together |
| `rd_ready` | GEMM Tile `in_ready` |
| `rd_tag` | e.g. the last-beat flag of a tile, for the controller |

## Interface

Table "A Buffer and B Tile Buffer parameters and ports" lists the parameters and ports. Both buffers have the same write port and the same read port; the B Tile Buffer adds four signals that manage its two banks.

**Table: A Buffer and B Tile Buffer parameters and ports**

| Name | Dir. | Width | Description |
| --- | --- | --- | --- |
| **Both buffers** | | | |
| `WIDTH`, `TAG_WIDTH` | – | – | Beat width 128; width of the read tag. |
| `clk`, `rst_n` | in | 1 | Clock; synchronous active-low reset. |
| `wr_en`, `wr_addr`, `wr_data` | in | 1, AW, 128 | Write one beat (always taken in the A Buffer). |
| `rd_req_valid`, `rd_req_ready` | in, out | 1 | Read request handshake. |
| `rd_addr`, `rd_tag_in` | in | AW, `TAG_WIDTH` | Address to read; side information. |
| `rd_valid`, `rd_ready` | out, in | 1 | Read data handshake. |
| `rd_data`, `rd_tag` | out | 128, `TAG_WIDTH` | Beat read 3 cycles earlier and its tag. |
| **A Buffer** | | | |
| `DEPTH` | – | – | 12,288 beats ($8\times1536$); AW $= 14$. |
| **B Tile Buffer** | | | |
| `BANK_DEPTH` | – | – | 2048 beats per bank; AW $= 11$ (address within a bank). |
| `wr_bank_ready` | out | 1 | A bank is free for the loader. |
| `wr_commit` | in | 1 | The tile in the write bank is complete. |
| `rd_tile_valid` | out | 1 | A complete tile is ready for the controller. |
| `rd_release` | in | 1 | The controller is done with the read bank. |

## Operation

Both buffers are built from UltraRAM (URAM288 blocks of 4096 words of 72 bits), so a 128-bit beat occupies two URAMs side by side (figure "URAM organization of the A Buffer and the B Tile Buffer").

**A Buffer.** The URAM288 blocks are described in [amd_ug573]. The 12,288 beats of the A Buffer need three URAMs in depth, that is, **6 URAM** in total. The three depths are cascaded: the read data of the addressed depth passes through the URAM cascade to the output.

**B Tile Buffer.** The B Tile Buffer uses **2 URAM**, each split into bank 0 (addresses 0 to 2047) and bank 1 (addresses 2048 to 4095). A bank holds one tile of up to 1536 beats. Its words 1536 to 1541 hold the 6 header beats of the COL packet, with the column fields and the bias ([GEMM Loader](gemm_loader.md)); the remaining words are unused. The bank control keeps track of the write bank, the read bank and the number of full banks (0, 1 or 2), from which `wr_bank_ready` and `rd_tile_valid` are derived.

**Read pipeline.** Both buffers use the same read pipeline of three registers: the URAM read, the URAM output register and the cascade register. Read data therefore appears **3 cycles** after its request, which settles the URAM latency question I03. The whole pipeline advances only when its output is empty or is being taken, so it holds its contents under back-pressure, like the Rescale Unit, and its output can feed the GEMM Tile directly.

> Figure omitted (URAM organization of the A Buffer and the B Tile Buffer); the TikZ source is in git history (`docs/draft/figures/`).

**Read timing example.** Figure "Read port with four requests and one cycle of back-pressure" shows four requests $a_0$ to $a_3$, taken at steps 0 to 3. $D_0$ becomes valid after step 2, three edges after its request (BF3). In cycle 4, `rd_ready` is 0: $D_1$ stays on `rd_data`, the pipeline holds, and `rd_req_ready` is 0 for that cycle (BF4). $D_1$ to $D_3$ are then taken at steps 5, 6 and 7.

> Figure omitted (Read port with four requests and one cycle of back-pressure); the TikZ source is in git history (`docs/draft/figures/`).

**Ping-pong example.** Figure "B Tile Buffer ping-pong over three tiles (not to scale)" follows three $B$ tiles through the B Tile Buffer. The loader writes T0 into bank 0 and commits it; `rd_tile_valid` rises, and the controller reads T0 while the loader writes T1 into bank 1. After the commit of T1 both banks are full and `wr_bank_ready` falls, so the loader waits and the input stream is stalled. When the controller releases T0, bank 0 becomes free again: the loader writes T2 into it, while the controller continues with T1 from bank 1.

> Figure omitted (B Tile Buffer ping-pong over three tiles (not to scale)); the TikZ source is in git history (`docs/draft/figures/`).

## Functional Requirements

**Table: A Buffer and B Tile Buffer functional requirements**

| ID | Requirement |
| --- | --- |
| BF1 | `rst_n` = 0 empties the read pipeline (`rd_valid` = 0, no request in flight is answered). The memories are not reset: they keep their contents, and a write in the reset cycle still lands. The B Tile Buffer has no full bank. |
| BF2 | A read returns the word at its address at the edge the request is taken. A read and a write of the same address in the same cycle is not specified. |
| BF3 | With `rd_ready` = 1 one beat per cycle; data is valid 3 edges after its request. |
| BF4 | While `rd_valid` = 1 and `rd_ready` = 0 the pipeline holds, `rd_req_ready` = 0 and the outputs do not change. No beat is lost, repeated or reordered. |
| BF5 | `rd_tag` is the `rd_tag_in` of the same request. |
| BF6 | B Tile Buffer: `wr_bank_ready` = (full banks $< 2$), `rd_tile_valid` = (full banks $> 0$). |
| BF7 | B Tile Buffer: `wr_commit` makes the write bank full and moves the write side to the other bank; `rd_release` frees the read bank and moves the read side. Both in one cycle are allowed. |
| BF8 | B Tile Buffer: writes go to the write bank, reads to the read bank of the cycle the request is taken; writing tile $n+1$ never changes tile $n$. |
| BF9 | B Tile Buffer: `wr_en` and `wr_commit` are ignored while no bank is free; `rd_release` is ignored while no bank is full. |

## Implementation Results

The synthesis tool infers exactly the planned UltraRAMs. The A Buffer uses 6 URAM, 2 LUTs and 259
flip-flops, and the B Tile Buffer 2 URAM, 6 LUTs and 135 flip-flops; neither uses block RAM or DSP
slices. Both meet the 200 MHz target, with a worst setup slack of
1.625 ns for the A Buffer, on the path through the URAM cascade, and
2.892 ns for the B Tile Buffer (post-route reports in `hw/synth/reports/`). Test T13 checks
requirements BF1 to BF9 (table "Test plan").
