---
tags: [hw, spec, array_drain]
---

# Array Drain

← [Hardware spec index](00%20-%20Hardware%20Index.md)

RTL: [`hw/rtl/gemm/array_drain.sv`](../../hw/rtl/gemm/array_drain.sv) · Tests: [`hw/testcases/array_drain/`](../../hw/testcases/array_drain/)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

`hw/rtl/gemm/array_drain.sv`. The Array Drain reads the results of a finished tile out of the systolic array.

**Problem.** In an output-stationary array, the $16\times16$ results of a tile remain in the 256 accumulators when the computation ends, all available at the same time. The rescale path behind the array, however, processes one row of 16 values per cycle, with one Rescale Unit per column. Rescaling all 256 values at once would require 256 Rescale Units, about 768 DSP slices or more than half of the 1,248 slices of the device, for a step that takes only 16 cycles per tile. The Array Drain therefore serializes the results: it reads the accumulators one row at a time, from row 0 to row 15, and passes each row on through a valid/ready handshake. While it reads, the array must keep its accumulators, so the drain reports that it is busy.

## Position in the Design

Figure "Array Drain in the GEMM Tile. Solid: data; dotted: control." shows the drain in the GEMM Tile. After the last flush step of a tile, the sequencer starts the drain and keeps the array stalled while the drain is busy. As soon as the last row has been read, the array may be cleared and the next tile started, even if that last row is still waiting to be accepted downstream. The row index travels with each row so that the Rescale Units can select the matching row scale.

> Figure omitted (Array Drain in the GEMM Tile. Solid: data; dotted: control.); the TikZ source is in git history (`docs/draft/figures/`).

## Interface

**Table: Array Drain parameters and ports**

| Name | Dir. | Width | Description |
| --- | --- | --- | --- |
| `ROWS`, `COLS` | – | – | Array size: 16, 16. Any values $\ge 1$. |
| `ACC_WIDTH` | – | – | Accumulator width: 32. |
| `clk`, `rst_n` | in | 1 | Clock; synchronous active-low reset. |
| `start`, `busy` | in, out | 1 | Start a drain; drain in progress, the array must hold its accumulators. |
| `acc_in[r][c]` | in | `ACC_WIDTH` s | All accumulators of the array. |
| `out_valid`, `out_ready` | out, in | 1 | Row handshake with the Rescale Units. |
| `out_data[c]` | out | `ACC_WIDTH` s | Accumulator of column $c$ of the current row. |
| `out_row`, `out_last` | out | $\lceil\log_2\mathtt{ROWS}\rceil$, 1 | Index of the current row; last row of the tile. |

## Operation

The drain consists of a row counter, a 16-to-1 row multiplexer and an output register (figure "Array Drain structure"). The counter selects one row of accumulators, 512 bits wide, and the multiplexer copies it into the output register together with its row index and a last-row flag. A new row is loaded whenever the output register is empty or its current row is being accepted. Without back-pressure, the drain therefore delivers one row per cycle and empties a tile in 16 cycles. When the downstream logic is not ready, the current row is held and no further row is loaded, so no row is lost or repeated.

> Figure omitted (Array Drain structure); the TikZ source is in git history (`docs/draft/figures/`).

The busy indication ends as soon as the last row has been loaded into the output register, without waiting for that row to be accepted. From that moment on the accumulators are no longer needed, which lets the next tile start one cycle earlier.

## Functional Requirements

**Table: Array Drain functional requirements**

| ID | Requirement |
| --- | --- |
| DR1 | Reset clears `busy` and `out_valid`, also during a drain. |
| DR2 | After a start, rows 0 to $\mathtt{ROWS}-1$ are output in order with their row index; the last-row flag marks only the final row. |
| DR3 | Each row is sampled from the array when it is loaded; the array must hold the rows that have not been loaded yet. |
| DR4 | While the output is not accepted, the current row is held and no row is loaded; no row is lost or repeated. |
| DR5 | `busy` is set by the start and cleared when the last row is loaded, without waiting for that row to be accepted. |
| DR6 | A start request during a drain is ignored. |
| DR7 | Without back-pressure, a drain takes exactly `ROWS` cycles, and row 0 is available one cycle after the start. |

## Implementation Results

The 512-bit row multiplexer dominates the cost: 2,076 LUTs together with 1,024 F7 and 512 F8
multiplexers, and 564 flip-flops, of which 512 form the output register. No DSP or block RAM is
used. The block meets the 200 MHz target with a worst setup slack of
2.827 ns (post-route reports in `hw/synth/reports/`). The array is stalled during the drain;
overlapping the drain with the next tile is discussed as open issue I06 ([Open Issues](06%20-%20Open%20Issues.md)).
