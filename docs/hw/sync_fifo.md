---
tags: [hw, spec, sync_fifo]
---

# Synchronous FIFO

← [Hardware spec index](00%20-%20Hardware%20Index.md)

RTL: [`hw/rtl/common/sync_fifo.sv`](../../hw/rtl/common/sync_fifo.sv) · Tests: [`hw/testcases/sync_fifo/`](../../hw/testcases/sync_fifo/)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

`hw/rtl/common/sync_fifo.sv`. The Synchronous FIFO is a generic first-in first-out buffer with a single clock and configurable width and depth. It is placed in `common/` because it is not specific to MiniLM. In the accelerator, it serves as the ***Output FIFO*** inside the Output Packer ([Output Packer](out_packer.md)), between the result path and the output stream to memory.

**Problem.** The GEMM Tile produces results in bursts: 16 result rows at the end of every tile. The output stream, in contrast, can only send data when the AXI DMA accepts it, and the DMA may pause for many cycles. Without a buffer, every pause of the DMA would immediately stall the whole computation. The Output FIFO decouples the two sides: it stores rows that have been computed but not yet sent, and slows down the result path only when it is full.

## Position in the Design

Figure "Output FIFO in the Output Packer. Thick: data." shows the FIFO inside the Output Packer. One word is one result row from the Rescale Units: 16 Q.16 values (512 bits) and the `tlast` flag of the row, 513 bits in all. On the write side, the inverted `full` flag serves as the ready signal of the result path, so a full FIFO stalls the Rescale Units and the Array Drain. On the read side, the beat select of the packer cuts `rd_data` into four 128-bit stream beats; $\neg$`empty` is the stream valid, and the row is removed (`rd_en`) with its fourth beat.

> Figure omitted (Output FIFO in the Output Packer. Thick: data.); the TikZ source is in git history (`docs/draft/figures/`).

**Choice of depth.** One tile produces 16 result rows. A depth of 16 rows therefore stores the complete output of one tile, so the drain of a tile never has to wait as long as the previous tile has already been sent. Because the FIFO stores rows rather than stream beats, it takes one row per cycle, so the drain is not slowed down to the stream rate of one beat per cycle. A deeper FIFO would not increase the throughput: over a whole layer the output occupies only about 16 % of the cycles (table "Tiles per encoder layer at $L = 128$"). Only in the attention-score phase is the output dense enough to exceed a slow DMA, and avoiding every stall there would require about 19k words of buffering, far beyond a reasonable on-chip FIFO. In that phase the result path is simply slowed down; this costs cycles but never changes the results. With 16 rows the FIFO fits in LUTRAM and needs no block RAM.

## Interface

Table "Synchronous FIFO parameters and ports" lists the parameters and ports. The FIFO uses a ***show-ahead*** (also called first-word fall-through) read port: the oldest word is always visible on `rd_data`, and `rd_en` only removes it. This makes `rd_en` equivalent to the ready signal of a valid/ready handshake, so the FIFO connects directly to an AXI4-Stream interface.

**Table: Synchronous FIFO parameters and ports**

| Name | Dir. | Width | Description |
| --- | --- | --- | --- |
| `DATA_WIDTH` | – | – | Bits per word, $\ge 1$; 513 for the Output FIFO (a row and its `tlast` flag). |
| `DEPTH` | – | – | Capacity in words, $\ge 1$, not necessarily a power of two; 16 for the Output FIFO. |
| `clk`, `rst_n` | in | 1 | Clock; synchronous active-low reset, which empties the FIFO. |
| `wr_en`, `wr_data` | in | 1, `DATA_WIDTH` | Write request and the word to write. |
| `rd_en` | in | 1 | Read request: remove the oldest word. |
| `rd_data` | out | `DATA_WIDTH` | Oldest word, valid whenever the FIFO is not empty. |
| `full`, `empty` | out | 1 | FIFO full; FIFO empty. |
| `level` | out | $\lceil\log_2(\mathtt{DEPTH}+1)\rceil$ | Number of stored words. |

## Operation

The FIFO is organized as a circular buffer of `DEPTH` words with a write pointer, a read pointer and an occupancy counter (figure "Synchronous FIFO structure"). Its operation can be summarized as follows:

- **Write.** A word is accepted when the FIFO is not full, or when a read takes place in the same cycle. It is stored at the write pointer, which then advances.
- **Read.** A read is accepted when the FIFO is not empty. The read pointer advances, and the next word appears on `rd_data`.
- **Occupancy.** The counter increases on a write alone, decreases on a read alone and is unchanged otherwise. Both pointers wrap around at the end of the buffer, so any depth is supported.

> Figure omitted (Synchronous FIFO structure); the TikZ source is in git history (`docs/draft/figures/`).

The `full` and `empty` flags are derived from the registered occupancy counter, so they never depend combinationally on the read or write requests. This keeps the ready signal of the AXI stream out of the timing path of the result pipeline. The price is a single idle cycle when a writer waits on a full FIFO, which has no measurable effect on throughput. With simultaneous reads and writes, the FIFO transfers one word per cycle at any fill level, and a word written into an empty FIFO can be read in the next cycle.

## Functional Requirements

**Table: Synchronous FIFO functional requirements**

| ID | Requirement |
| --- | --- |
| FI1 | Reset empties the FIFO; requests in the reset cycle are ignored. The stored data itself is not cleared. |
| FI2 | A read is accepted only when the FIFO is not empty. There is no bypass: a word written into an empty FIFO is not readable in the same cycle. |
| FI3 | A write is accepted when the FIFO is not full, or when a read is accepted in the same cycle; otherwise it is ignored. |
| FI4 | Whenever the FIFO is not empty, `rd_data` shows the oldest word, and it stays stable until that word is read. |
| FI5 | Words leave in the order they were written, each exactly once, also across pointer wrap-around. |
| FI6 | `level` counts the stored words; `empty` and `full` correspond to a level of 0 and `DEPTH`. |
| FI7 | Simultaneous reads and writes sustain one word per cycle at any level, including full. |
| FI8 | Invalid parameters (`DATA_WIDTH` or `DEPTH` below 1) stop the simulation. |

## Implementation Results

The memory has no reset and an asynchronous read port, so Vivado maps it to LUTRAM. Block RAM is not suitable here because its read port is registered, which would break the show-ahead behavior. For the Output FIFO ($16\times513$ bits) one RAM32M16 holds 14 bits of 32 words, so the memory needs $\lceil513/14\rceil = 37$ RAM32M16, i.e. 296 LUTs, plus about 15 flip-flops for the pointers and the counter, as measured inside `out_packer` (post-route reports in `hw/synth/reports/`). Test T08 ([Test Plan](05%20-%20Verification%20Plan.md#test-plan)) checks requirements FI1 to FI7 against an independent queue model under reset, empty, full and random traffic. Placed and routed on its own (wrapper `hw/synth/wrappers/sync_fifo_ooc.sv`, $64\times128$ bits, every input and output registered), the FIFO uses 167 LUTs, 148 of them as LUTRAM, and 19 flip-flops, without DSP slices, block RAM or UltraRAM, and meets the 200 MHz target with a worst setup slack of 3.050 ns, from the write pointer to the write address of the LUTRAM; hold slack 0.019 ns, pulse-width slack 1.738 ns (reports in `hw/synth/reports/sync_fifo/`, 2026-12-13). 
