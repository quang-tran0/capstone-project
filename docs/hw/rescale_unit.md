---
tags: [hw, spec, rescale_unit]
---

# Rescale Unit

← [Hardware spec index](00%20-%20Hardware%20Index.md)

RTL: [`hw/rtl/gemm/rescale_unit.sv`](../../hw/rtl/gemm/rescale_unit.sv) · Tests: [`hw/testcases/rescale_unit/`](../../hw/testcases/rescale_unit/)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

`hw/rtl/gemm/rescale_unit.sv`. The Rescale Unit converts the integer result of the systolic array back into the Q.16 fixed-point format used by the rest of the encoder.

## Problem

The array multiplies INT8 *codes*, not real numbers, so its accumulators have no physical unit. The required conversion follows from the quantization scheme of [Number Formats](02%20-%20Architecture.md#number-formats) and can be derived in four steps.

1. **Each code represents a real value through a scale.** The real value of an operand is its code multiplied by a scale, and every scale is written as an integer times a power of two: \[ a_{ik} \approx A_{ik}\cdot S^{row}_i,\qquad b_{kj} \approx B_{kj}\cdot S^{col}_j,\qquad S = m\cdot 2^{-n}. \] All codes of row $i$ of $A$ (one token) share the scale $S^{row}_i$, and all codes of column $j$ of $B$ (one output channel) share the scale $S^{col}_j$.
2. **The scales factor out of the sum.** Since neither scale depends on $k$, the real result is the accumulator multiplied by the product of the two scales, plus the bias: \[ c_{ij} = \sum_k a_{ik} b_{kj} + \mathrm{bias}_j \approx \mathrm{acc}_{ij}\cdot S^{row}_i\, S^{col}_j + \mathrm{bias}_j . \]
3. **The product of two scales has the same form.** Because $S^{row}_i S^{col}_j = (m^{row}_i m^{col}_j)\cdot 2^{-(n^{row}_i + n^{col}_j)}$, the conversion reduces to one integer multiplication and one shift. Neither division nor floating-point arithmetic is required.
4. **The result is expressed in Q.16 and rounded.** Expressing the result in units of $2^{-16}$ shortens the shift by 16 bits; the processor folds this constant into the row field, $s^{row}_i = n^{row}_i - 16$ (table "Job fields per matrix product"). The shift rounds to the nearest integer by adding half of the last kept bit before shifting.

Together these steps give the operation of one Rescale Unit, which is Eq. (job):

$$
C_{ij} = \operatorname{rshift}\big(\mathrm{acc}_{ij}\cdot m^{row}_i\cdot m^{col}_j,\
           s^{row}_i + n^{col}_j\big) + b_j ,
  \qquad \operatorname{rshift}(v, s) = (v + 2^{s-1}) \gg s .
$$

For $s \le 0$ the value is shifted left instead, and no rounding is needed. The operation is bit-exact with `Scale.rescale` of the golden model ([The GEMM Job](02%20-%20Architecture.md#the-gemm-job)). Table "Symbols of the rescale" lists the symbols.

**Table: Symbols of the rescale**

| Symbol | Port | Meaning |
| --- | --- | --- |
| $\mathrm{acc}_{ij}$ | `acc` | $\sum_k A_{ik}B_{kj}$, integer sum of code products, from the array. |
| $m^{row}_i$, $s^{row}_i$ | `m_row`, `s_row` | Multiplier of the row scale, and its exponent minus 16. |
| $m^{col}_j$, $n^{col}_j$ | `m_col`, `n_col` | Multiplier and exponent of the column scale. |
| $b_j$ | `bias` | Bias of column $j$ in Q.16; 0 for the score and context products. |
| $s$ | – | Total shift $s^{row}_i + n^{col}_j$, in $[-16, 61]$. |
| $C_{ij}$ | `out_data` | Result in Q.16: real value $= C_{ij}/2^{16}$. |

## Position in the Design

The GEMM Tile contains 16 Rescale Units, one per column, so that a complete row from the Array Drain is converted in every cycle (figure "Rescale Units in the GEMM Tile. Solid: data; dotted: control."). All 16 units receive the same row fields, looked up with the row index supplied by the drain, while each unit has its own column fields and bias. The units share their handshake signals and therefore operate in lockstep. Their results form one result row for the Output Packer.

> Figure omitted (Rescale Units in the GEMM Tile. Solid: data; dotted: control.); the TikZ source is in git history (`docs/draft/figures/`).

## Interface

**Table: Rescale Unit parameters and ports**

| Name | Dir. | Width | Description |
| --- | --- | --- | --- |
| `TAG_WIDTH` | – | – | Width of the side information carried with each element. |
| `clk`, `rst_n` | in | 1 | Clock; synchronous active-low reset. |
| `in_valid`, `in_ready` | in, out | 1 | Input handshake. |
| `acc` | in | 32 s | Accumulator; must fit 26 signed bits. |
| `m_row`, `s_row` | in | 20, 7 s | Row fields of table "Job fields per matrix product". |
| `m_col`, `n_col`, `bias` | in | 7, 5, 32 s | Column fields and bias. |
| `in_tag`, `out_tag` | in, out | `TAG_WIDTH` | Side information (row index, last-row flag), returned with the result. |
| `out_valid`, `out_ready` | out, in | 1 | Output handshake. |
| `out_data` | out | 32 s | Result $C$ in Q.16. |
| `out_overflow` | out | 1 | The result or an input is out of range. |

## Operation

The unit is a seven-stage pipeline, shown in figure "Rescale Unit pipeline: each stage ends in a register (grey bar). /$n$ is the width of the value on the main path; $m$, $s$, the bias and the valid bit travel alongside.". The stages perform the following operations:

- **Stage 1 – Scale product.** Combines the row and column fields into a single multiplier $m = m^{row}m^{col}$ and a total shift $s = s^{row} + n^{col}$.
- **Stages 2–3 – Main multiplication.** Computes $\mathrm{acc}\cdot m$, a $26\times27$-bit product, in DSP slices with their internal pipeline registers.
- **Stage 4 – Rounding.** Adds the rounding constant $2^{s-1}$ when the result is to be shifted right.
- **Stages 5–6 – Shift.** A 72-bit barrel shifter, split into a coarse shift by a multiple of 8 bits and a fine shift of 0 to 7 bits, so that each stage fits within one clock cycle.
- **Stage 7 – Bias and range check.** Adds the bias and checks that the result fits in 32 bits.

> Figure omitted (Rescale Unit pipeline: each stage ends in a register (grey bar). /$n$ is the width of the value on the main path; $m$, $s$, the bias and the valid bit travel alongside.); the TikZ source is in git history (`docs/draft/figures/`).

The pipeline accepts one element per cycle and delivers its result seven cycles later. When the output is not accepted, the whole pipeline stops, so no element is lost or reordered.

**Worked example.** The element $X\cdot W_Q$ of layer 0, token 1, channel 0 has the token scale $m_x = 76$, $n_x = 12$, the channel scale $m_w = 80$, $n_w = 16$, and the bias $-1202$ (Q.16). The array produces $\mathrm{acc} = -26,375$. Table "Worked example through the Rescale Unit pipeline" follows this element through the pipeline.

**Table: Worked example through the Rescale Unit pipeline**

| Stage | Operation | Value | Note |
| --- | --- | --- | --- |
| 1 | $m = m^{row}\cdot m^{col}$ | $6,080$ | $76 \cdot 80$ |
|  | $s = s^{row} + n^{col}$ | $12$ | $(12-16) + 16$; shift right |
| 2, 3 | $p = \mathrm{acc}\cdot m$ | $-160,360,000$ | $-26,375 \cdot 6,080$ |
| 4 | $r = p + 2^{s-1}$ | $-160,357,952$ | $+2^{11} = 2,048$ |
| 5, 6 | $q = r \gg 12$ | $-39,150$ | coarse shift 8, fine shift 4 |
| 7 | $C = q + b$ | $-40,352$ | $-39,150 - 1,202$; fits 32 bits |

The result $C = -40,352$ corresponds to $-40,352/2^{16} = -0.615723$, in agreement with the floating-point value $-0.6157$. The golden model and the RTL produce the same integer.

**Rounding mode.** Adding $2^{s-1}$ before an arithmetic right shift rounds to the nearest integer and resolves ties towards $+\infty$ for both signs (table "Rounding of $p \gg 2$ ($s = 2$, $2^{s-1} = 2$)"). This mode was chosen because it is the one implemented by the golden model; round-half-even or round-half-away-from-zero would differ on ties and break bit-exactness.

**Table: Rounding of $p \gg 2$ ($s = 2$, $2^{s-1} = 2$)**

| $p$ | $p / 4$ | $(p + 2) \gg 2$ | Rule |
| --- | --- | --- | --- |
| $6$ | $1.5$ | $2$ | tie, up |
| $-5$ | $-1.25$ | $-1$ | nearest |
| $-6$ | $-1.5$ | $-1$ | tie, up (towards $+\infty$) |
| $-7$ | $-1.75$ | $-2$ | nearest |

## Functional Requirements

**Table: Rescale Unit functional requirements**

| ID | Requirement |
| --- | --- |
| RS1 | Reset empties the pipeline; no element in flight is output. |
| RS2 | Whenever no overflow is reported, the result equals Eq. (job) bit for bit. |
| RS3 | Rounding is half up: $(v + 2^{s-1}) \gg s$ for $s>0$; a left shift by $-s$ for $s\le0$. |
| RS4 | One element per cycle; each result is available seven cycles after its input. |
| RS5 | When the output is not accepted, the whole pipeline holds; no element is lost, repeated or reordered. |
| RS6 | An overflow is reported when the result does not fit 32 signed bits, when the accumulator does not fit 26 signed bits, or when the total shift is outside $[-16, 61]$. |
| RS7 | The side information of each element is returned unchanged with its result. |

## Implementation Results

One unit uses 3 DSP48E2 slices (two for the $26\times27$ product and one for the $20\times7$ scale product), 646 LUTs and 318 flip-flops. Most of the LUTs are taken by the 72-bit barrel shifter and the 64-bit rounding adder. The unit meets the 200 MHz target with a worst setup slack of 1.960 ns (post-route reports in `hw/synth/reports/`). The 16 units of the GEMM Tile use 48 DSP slices in total. Because the units follow the drain at one row per cycle, their latency overlaps the computation of the next tile and does not lengthen the tile period. 
