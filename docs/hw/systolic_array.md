---
tags: [hw, spec, systolic_array]
---

# Systolic Array

← [Hardware spec index](00%20-%20Hardware%20Index.md)

RTL: [`hw/rtl/gemm/systolic_array.sv`](../../hw/rtl/gemm/systolic_array.sv) · Tests: [`hw/testcases/systolic_array/`](../../hw/testcases/systolic_array/)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

`hw/rtl/gemm/systolic_array.sv`. The Systolic Array is the computing core of the accelerator. It multiplies a $16\times K$ tile of $A$ by a $K\times16$ tile of $B$ and leaves the $16\times16$ result in the accumulators of its PEs, with PE$(i,j)$ holding

$$
C_{ij} = \sum_{k=0}^{K-1} A_{ik}\,B_{kj}.
$$

A direct implementation of this product would need either 256 independent multipliers, each with its own access to the operand memories, or a wide broadcast network that delivers every operand to 16 multipliers at once. Both approaches scale poorly in routing and in memory bandwidth. A systolic array avoids the problem by connecting each PE only to its nearest neighbors: operands are passed from cell to cell, so each memory read is reused 16 times and all wires remain short.

## Structure

The array is a $\mathtt{ROWS}\times\mathtt{COLS}$ mesh of PEs ([PE – Processing Element](pe.md)), $16\times16$ in the GEMM Tile, as illustrated in figure "Systolic array structure, $3\times3$ instance. Orange: $A$ and its valid, moving right; teal: $B$ and its valid, moving down; n.c.: not connected. Every PE has an `acc_out` tap; only one is labelled.". Row $r$ of the array receives one stream of $A$ operands at its left edge, and column $c$ receives one stream of $B$ operands at its top edge. Inside the array, $A$ moves one column to the right and $B$ one row down per step. The outputs of the last column and the last row are not used, so synthesis removes the corresponding registers. The control signals `step_en` and `acc_clear` are distributed unchanged to every PE, and all 256 accumulators can be read in parallel.

> Figure omitted (Systolic array structure, $3\times3$ instance. Orange: $A$ and its valid, moving right; teal: $B$ and its valid, moving down; n.c.: not connected. Every PE has an `acc_out` tap; only one is labelled.); the TikZ source is in git history (`docs/draft/figures/`).

The array deliberately contains nothing but PEs: it has no input or output registers and no controller. The tasks around it are assigned to dedicated blocks. The Skew Buffers ([Skew Buffer](skew_buffer.md)) prepare the input streams, the Array Drain ([Array Drain](array_drain.md)) reads the results, and the sequencer of the GEMM Tile ([GEMM Tile](gemm_tile.md)) decides when to clear, advance and read the array. This separation keeps the array regular and easy to verify at any size.

## Interface

Table "Systolic array parameters and ports" lists the parameters and ports. The size of the array is a parameter; the design is verified at several sizes from $1\times1$ to $16\times16$.

**Table: Systolic array parameters and ports**

| Name | Dir. | Width | Description |
| --- | --- | --- | --- |
| `ROWS`, `COLS` | – | – | Mesh size; 16 × 16 in `gemm_tile`. Any value $\ge 1$ works. |
| `A_WIDTH`, `B_WIDTH`, `ACC_WIDTH` | – | – | Passed to every PE: 8, 8, 32. |
| `clk`, `rst_n` | in | 1 | Clock; synchronous active-low reset, to every PE. |
| `step_en` | in | 1 | Advance every PE one step; 0 stalls the whole array. |
| `acc_clear` | in | 1 | Clear every accumulator. |
| `a_in[r]`, `a_valid_in[r]` | in | `A_WIDTH` s, 1 | Operand stream of row $r$, from lane $r$ of Skew Buffer A. |
| `b_in[c]`, `b_valid_in[c]` | in | `B_WIDTH` s, 1 | Operand stream of column $c$, from lane $c$ of Skew Buffer B. |
| `acc_out[r][c]` | out | `ACC_WIDTH` s | Accumulator of PE$(r,c)$. |

## Operation

For $A_{ik}$ and $B_{kj}$ to be multiplied, both must reach PE$(i,j)$ in the same step. $A_{ik}$ needs $j$ hops to the right and $B_{kj}$ needs $i$ hops down, so the operands are fed to the array with a ***skew***: row $i$ receives $A_{ik}$ at step $k+i$ and column $j$ receives $B_{kj}$ at step $k+j$ ([Array Dataflow](02%20-%20Architecture.md#array-dataflow)). Both operands then meet at PE$(i,j)$ at step $k+i+j$.

As a result, all PEs on one anti-diagonal ($i+j$ constant) work on the same term $k$, and the computation spreads through the array as a diagonal ***wavefront*** from the top-left to the bottom-right corner (figure "Wavefront in a $3\times3$ array with $K = 3$, one panel per step $s$. A cell is PE$(i,j)$; the number is the term $k = s-i-j$ it adds at that step."). Before the wavefront arrives, a PE sees only invalid operands and waits; after the last term has passed, it again sees only invalid operands and holds its result.

> Figure omitted (Wavefront in a $3\times3$ array with $K = 3$, one panel per step $s$. A cell is PE$(i,j)$; the number is the term $k = s-i-j$ it adds at that step.); the TikZ source is in git history (`docs/draft/figures/`).

**Latency.** PE$(i,j)$ adds its last term at step $K-1+i+j$. The last PE, $(15,15)$, therefore finishes 30 steps after the last operand has entered, and one tile occupies the array for $K + 30$ steps. These 30 additional steps are the *flush* phase of table "Cycles of one output tile". A stall cycle freezes every PE at once; it lengthens the tile by one cycle but does not change the order in which the operands meet, so the result is unaffected.

**Role of the valid bits.** Because a PE accumulates only when both of its operands are valid, the valid bits allow the same array to handle three situations without additional logic:

- **Flush:** after the last operand, invalid slots are fed in, and the PEs that have already finished keep their results.
- **Partial tiles:** when a job has fewer than 16 rows or columns left, the unused lanes stay invalid, and the corresponding results remain zero.
- **Bubbles:** an invalid slot in the input stream is simply skipped by every PE it reaches.

**Clearing and reading.** `acc_clear` resets all accumulators one cycle before the first operand of a tile. Once a tile is complete, the accumulators hold their values until the next clear, which allows the Array Drain to read them while the array is stalled.

## Implementation Results

The $16\times16$ array uses 256 DSP48E2 slices, 3,808 flip-flops and 143 LUTs, and meets the 200 MHz target with a worst setup slack of 1.070 ns (post-route reports in `hw/synth/reports/`). The critical path is `step_en`, which fans out to all 256 PEs. It is therefore driven directly from a register and is replicated in the GEMM Tile (I02, [Open Issues](06%20-%20Open%20Issues.md)). Tests T06 and T07 (table "Test plan") compare the accumulators with a reference matrix product for zero and identity matrices, extreme values, $K$ up to 1536, partial tiles, bubbles, stalls, clear and reset, at sizes from $1\times1$ to $16\times16$. 
