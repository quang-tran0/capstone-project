---
tags: [hw, spec, skew_buffer]
---

# Skew Buffer

← [Hardware spec index](00%20-%20Hardware%20Index.md)

RTL: [`hw/rtl/gemm/skew_buffer.sv`](../../hw/rtl/gemm/skew_buffer.sv) · Tests: [`hw/testcases/skew_buffer/`](../../hw/testcases/skew_buffer/)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

`hw/rtl/gemm/skew_buffer.sv`. The Skew Buffer converts the operand stream read from memory into the staggered schedule required by the systolic array.

**Problem.** The A Buffer and the B Tile Buffer deliver one ***beat*** per step: 16 INT8 codes that share the same index $k$, namely one column of the $A$ tile or one row of the $B$ tile. The array, however, needs these 16 values at different times ([Systolic Array](systolic_array.md)): row $i$ must receive $A_{ik}$ at step $k+i$, and column $j$ must receive $B_{kj}$ at step $k+j$. If a whole beat entered the array at once, the operands would meet only on the main diagonal. The Skew Buffer solves this by delaying lane $i$ of each beat by $i$ steps, so that a beat which arrives as a vertical line enters the array as a diagonal.

## Position in the Design

The Skew Buffers only touch the edge of the array (figure "Skew Buffer lanes feeding a $4\times4$ array"). Lane $i$ of Skew Buffer A feeds the first PE of row $i$, and lane $j$ of Skew Buffer B feeds the first PE of column $j$. Inside the array, the PEs then move the operands one position per step. PE$(i,j)$ therefore receives $A_{ik}$ after $i$ steps of delay in the Skew Buffer plus $j$ hops, and $B_{kj}$ after $j$ steps of delay plus $i$ hops: both at step $k+i+j$.

> Figure omitted (Skew Buffer lanes feeding a $4\times4$ array); the TikZ source is in git history (`docs/draft/figures/`).

The GEMM Tile contains two instances (figure "Skew Buffers in the GEMM Tile. Solid: data; dotted: control."). Skew Buffer A sits between the A Buffer and the left edge of the array; Skew Buffer B sits between the B Tile Buffer and the top edge. Both receive the same `step_en` as the array, so the delay lines advance and stall together with the PEs, and a stall never changes the alignment of the operands.

> Figure omitted (Skew Buffers in the GEMM Tile. Solid: data; dotted: control.); the TikZ source is in git history (`docs/draft/figures/`).

## Interface

**Table: Skew Buffer parameters and ports**

| Name | Dir. | Width | Description |
| --- | --- | --- | --- |
| `LANES` | – | – | Number of lanes: 16, one per array row (A) or column (B). Any value $\ge 1$ is supported. |
| `WIDTH` | – | – | Bits per lane: 8 (INT8 codes). |
| `clk`, `rst_n` | in | 1 | Clock; synchronous active-low reset. |
| `step_en` | in | 1 | Shift all lanes by one step; 0 holds them (stall). |
| `in_data[i]`, `in_valid[i]` | in | `WIDTH`, 1 | Lane $i$ of the input beat and its valid bit. |
| `out_data[i]`, `out_valid[i]` | out | `WIDTH`, 1 | Lane $i$ delayed by $i$ steps, to the corresponding array input. |

## Operation

Lane $i$ is a chain of $i$ delay stages, each holding one operand and its valid bit (figure "Skew Buffer structure: lane $i$ has $i$ stages"). Lane 0 needs no delay and is a direct connection. All stages are enabled by `step_en`, so the whole buffer either shifts by one step or holds. The valid bit travels with its data, so invalid slots, used for flushing and for partial tiles, pass through the buffer exactly like real operands.

> Figure omitted (Skew Buffer structure: lane $i$ has $i$ stages); the TikZ source is in git history (`docs/draft/figures/`).

Two consequences of this structure affect the surrounding design. First, because lane 0 is a direct connection, row 0 and column 0 of the array are fed straight from the source of the beat; the GEMM Tile therefore places a register in front of the Skew Buffers, so that every array input comes from a flip-flop. Second, after the last beat of a tile, lane 15 still needs 15 steps to empty. These steps are part of the 30 flush steps of table "Cycles of one output tile", during which invalid beats are fed in. Apart from the skew itself, the buffer adds no latency.

## Functional Requirements

**Table: Skew Buffer functional requirements**

| ID | Requirement |
| --- | --- |
| SK1 | Reset clears the valid bits of the delayed lanes; the data stages are not reset. |
| SK2 | When the buffer advances every cycle, lane $i\ge1$ outputs the data and valid bit it received $i$ steps earlier. |
| SK3 | During a stall, the delayed lanes hold their contents and ignore their inputs. |
| SK4 | Every lane carries its own valid bit; invalid slots are shifted like valid ones. |
| SK5 | Lane 0 is a direct connection from input to output at all times, also during reset and stalls. |
| SK6 | Every delayed lane ends in a flip-flop; earlier stages may use shift-register LUTs. |

## Implementation Results

The delay stages are mapped to SRL16E shift-register LUTs followed by a final flip-flop, which stores long delays at a small cost. One 16-lane, 8-bit instance uses 135 LUTs (124 of them as shift registers) and 164 flip-flops, without DSP or block RAM, and meets the 200 MHz target with a worst setup slack of 3.546 ns (post-route reports in `hw/synth/reports/`). 
