---
tags: [hw, spec, architecture]
---

# Architecture

← [Hardware spec index](00%20-%20Hardware%20Index.md)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

## Overview

This document describes the architecture of the accelerator as a whole, before the individual blocks are presented in [Functional Description](00%20-%20Hardware%20Index.md).

The PL implements a single, generic GEMM engine (figure "PL submodules of the TPU top"). Instead of building a dedicated datapath for each layer of the encoder, every matrix product is expressed in one common form and sent to the engine as a *job* ([The GEMM Job](#the-gemm-job)); all other operations run on the PS. Within a job, data moves through the engine in three stages:

1. `gemm_loader` parses the input stream ([Stream Format](#stream-format)) into `a_buffer`, `b_tile_buffer` and the scale and bias registers.
2. For each $16\times16$ output tile, `gemm_ctrl` streams one column of $A$ and one row of $B$ per step through the two `skew_buffer`s into `systolic_array` ([Array Dataflow](#array-dataflow)).
3. `array_drain` reads the finished accumulators one row per cycle, `rescale_unit` applies Eq. (job), and `out_packer` sends the rows out.

The rest of this document fixes the conventions shared by all blocks: the clock and reset scheme, the number formats, the definition of a job, the stream format, the dataflow of the array, the tiling order and the resulting performance budget. The chapter ends with the scope of the project, the status of every module and the organization of the source tree.

## Clocking and Reset

The whole PL runs on one clock, `clk` = `pl_clk0`, at 200 MHz (a period of
5.000 ns). The DMA and the interconnect use the same clock, so the PL contains no
clock-domain crossing.

The reset `rst_n` is synchronous and active low. It initializes every register that defines the state of the design: control registers, valid bits, FIFO pointers and accumulators. Wide datapath registers, such as forwarded operands and FIFO or buffer storage, are deliberately not reset. Omitting their reset saves logic and allows the synthesis tool to map them to DSP, SRL, LUTRAM or URAM resources. Their content is never used while the matching valid bit is 0, so the missing reset has no effect on the results.

## Number Formats

The accelerator uses only a few integer formats, listed in table "Data formats". Matrix operands are narrow INT8 codes, which keeps the multipliers small; the scales that give these codes a real value are kept outside the matrix product and are applied once per result. The scale form $m\cdot2^{-n}$ is the fixed-point multiplier of [jacob2018quantization], and the per-token and per-channel scales correspond to the vector-wise quantization of [dettmers2022llmint8]. All other values, including the results, use one wide fixed-point format, so that they can be added directly.

**Table: Data formats**

| Name | Format | Use |
| --- | --- | --- |
| Code | INT8, $[-127,127]$ | GEMM operands $A$ and $B$ (probabilities $P$: $0..127$). |
| Accumulator | INT32 | PE accumulator, $\sum_k A_{ik}B_{kj}$. |
| Row scale | $m^{row}$ u20, $s^{row}$ s7 | Per row of $A$, folded on the PS (table "Job fields per matrix product"). |
| Column scale | $m^{col}$ u7, $n^{col}$ u5 | Per column of $B$. |
| Result | INT32, Q.16 | Residual stream, layer outputs, bias. |

## The GEMM Job

A job takes $A$ ($M\times K$, INT8) and $B$ ($K\times N$, INT8) and computes

$$
C_{ij} = \operatorname{rshift}\!\Big(\big(\textstyle\sum_{k<K} A_{ik} B_{kj}\big)
           \cdot m^{row}_i \cdot m^{col}_j,\ \ s^{row}_i + n^{col}_j\Big) + b_j ,
$$

where $\operatorname{rshift}(v,s)$ rounds half up (`Fixed.round_shift`):

$$
\operatorname{rshift}(v,s) =
  \begin{cases}
    (v + 2^{s-1}) \gg s & s > 0,\\
    v \ll (-s)          & s \le 0.
  \end{cases}
$$

All six products of an encoder layer are instances of this single operation; only the content of the fields changes from one product to the next, as shown in table "Job fields per matrix product".

**Table: Job fields per matrix product**

| Product | $A$ rows | $B$ columns | $m^{row}$ | $s^{row}$ | $m^{col}$, $n^{col}$; bias |
| --- | --- | --- | --- | --- | --- |
| Q, K, V (one job, $N = 1152$) | $x$ per token | $[W_q\,\|\,W_k\,\|\,W_v]$ | $m_x$ | $n_x-16$ | weight scale; yes |
| Score, per head | $Q_h$ codes | $K_h^\top$ codes | $m_Q\cdot5793$ | $n_Q-1$ | $K$ token scale; 0 |
| Context, per head | $P$ codes | $V_h$ codes | recip. mantissa | $n_{recip}-16$ | $V$ channel scale; 0 |
| Attn. dense, FFN1, FFN2 | $x$ per token | $W$ | $m_x$ | $n_x-16$ | weight scale; yes |

The fields are bounded by $m^{row}m^{col}\le735,711\cdot127<2^{27}$ and $s^{row}+n^{col}\in[-16,61]$, which fixes the widths of the rescale datapath ([Rescale Unit](rescale_unit.md)).

Some constants of the model do not appear as separate operations in the hardware. The attention scaling factor $5793 = \operatorname{round}(2^{15}/\sqrt{32})$ and the offset $-16$, which converts the result to Q.16, are folded into the row fields by the PS. Because integer multiplication is associative, this folding does not change a single bit: the result is identical to that of `Linear.forward_quantized` and `SelfAttention` in the golden model.

This equivalence has been checked on real data (test T09). The function `gemm_job` in `model/golden/gemm_job.py` computes Eq. (job) from exactly these fields. The script `model/golden/check_gemm_job.py` runs the golden model on real sentences through all 12 layers and recomputes every Q, K, V, score, context, attention-dense and FFN product with `gemm_job`: all 3,844,368 results are equal bit for bit, without any 32-bit overflow. In addition, 200 random jobs covering the whole shift range $[-16, 61]$ match `Scale.rescale`.

Table "Job field values on real data (4 inputs, 12 layers)" gives the field values observed on real data. The rescale path must support the full ranges given above; the observed values show which part of these ranges is exercised in practice.

**Table: Job field values on real data (4 inputs, 12 layers)**

| Product | $m^{row}$ | $s^{row}$ | $m^{col}$ | $n^{col}$ | $s^{row}+n^{col}$ |
| --- | --- | --- | --- | --- | --- |
| Q, K, V | 64..127 | $-6$..$-3$ | 64..127 | 15..18 | 9..14 |
| Score | 370,752..735,711 | 10..13 | 64..127 | 11..14 | 21..27 |
| Context | 32,768..65,535 | 6..11 | 64..127 | 11..16 | 18..26 |
| Attn. dense | 64..127 | $-4$..1 | 64..127 | 14..18 | 11..19 |
| FFN1 | 64..127 | $-9$..$-4$ | 64..127 | 13..17 | 5..13 |
| FFN2 | 64..127 | $-8$..$-2$ | 64..127 | 11..17 | 3..15 |

## Stream Format

Operands and results are exchanged with the DMA as AXI4-Stream transfers of 128-bit beats. One beat holds 16 INT8 codes, which is exactly one edge vector of the array (byte 0 is lane 0). An $A$ beat is one column of an $A$ row tile, and a $B$ beat is one row of a $B$ column tile. The beats can therefore enter the array unchanged, apart from the skew described in [Array Dataflow](#array-dataflow). The stream carries no headers or lengths: its structure follows entirely from the job dimensions.

**Input.** The input stream of a job consists of packets of two kinds (table "Input stream, repeated `BATCH` times"). All `DIM_MT` ROW packets, which carry the row tiles of $A$ with their row scales, come first; they are followed by the `DIM_NT` COL packets, which carry the column tiles of $B$ with their column scales and bias.

**Table: Input stream, repeated `BATCH` times**

| Packet | Beats | Contents |
| --- | --- | --- |
| ROW, per row tile $rt$ | 4 | 16 words of 32 bits: `{5'b0, s_row[6:0], m_row[19:0]}` for rows $16rt..16rt{+}15$. |
|  | $K$ | beat $k$ = $A[16rt..16rt{+}15,\,k]$. |
| COL, per column tile $ct$ | 2 | 16 words of 16 bits: `{4'b0, n_col[4:0], m_col[6:0]}`. |
|  | 4 | 16 words of 32 bits: bias Q.16 (zeros for score and context). |
|  | $K$ | beat $k$ = $B[k,\,16ct..16ct{+}15]$. |

**Output.** The output stream follows the tiling order of [Tiling and On-chip Buffers](#tiling-and-on-chip-buffers), with the column tile $ct$ in the outer loop and the row tile $rt$ in the inner loop. Each tile produces 16 rows of 4 beats, and each row holds 16 int32 values in Q.16. `tlast` is set on the last beat of the job.

**Padding.** When $M$, $N$ or, for the context product, $K$ is not a multiple of 16, the PS pads the operands with zero codes and discards the padded results.

## Array Dataflow

The array is **output stationary** [chen2016eyeriss]: PE $(i,j)$ keeps its result $C_{ij}$ in its accumulator for the whole tile, while the operands move through the array. On every step (`step_en` = 1), each PE adds $a\cdot b$ to its accumulator if both inputs are valid, then passes $a$ one PE to the right and $b$ one PE down.

**Why the inputs are skewed.** $A_{ik}$ and $B_{kj}$ must reach PE $(i,j)$ on the same step. $A_{ik}$ needs $j$ hops to get there and $B_{kj}$ needs $i$ hops. If a whole beat entered the array at once, the two operands would arrive at steps $k+j$ and $k+i$, which match only on the diagonal. Each `skew_buffer` therefore delays lane $i$ by $i$ steps: \begin{center}

|  | Enters the array | Reaches PE $(i,j)$ |
| --- | --- | --- |
| $A_{ik}$, row $i$ | step $k+i$ | step $k+i+j$ |
| $B_{kj}$, column $j$ | step $k+j$ | step $k+i+j$ |

\end{center} Both operands now meet at step $s = k+i+j$; equivalently, at step $s$ PE $(i,j)$ works on term $k = s-i-j$. The inputs form a diagonal wavefront that moves from the top-left to the bottom-right corner (figure "Output-stationary dataflow in a $4\times4$ array. Row $i$ of $A$ and column $j$ of $B$ enter skewed by $i$ and $j$ steps; the element nearest the array enters first.").

> Figure omitted (Output-stationary dataflow in a $4\times4$ array. Row $i$ of $A$ and column $j$ of $B$ enter skewed by $i$ and $j$ steps; the element nearest the array enters first.); the TikZ source is in git history (`docs/draft/figures/`).

**Fill and drain.** PE $(i,j)$ adds its last term at step $K-1+i+j$, so results are ready along diagonals, not all at once. The last PE, $(15,15)$, finishes 30 steps after the last beat; these are the *flush* steps, during which the skew buffers send invalid beats. Stall and valid rules are in [Skew Buffer](skew_buffer.md).

## Tiling and On-chip Buffers

A job is generally larger than the $16\times16$ array, so it is split into tiles. The order in which the tiles are computed determines which operand must be kept on chip and how much memory traffic the job causes.

**Loop order.** The engine iterates over column tiles in the outer loop and over row tiles in the inner loop:

```text
load all ROW packets into a_buffer               # once per job
for ct in 0 .. NT-1:   # B tile ct in b_tile_buffer, tile ct+1 prefetched
  for rt in 0 .. MT-1:
    acc_clear; K steps; 30 flush steps; drain 16 rows -> rescale -> out
```

**Why this order.** With this order, the activation matrix $A$, which is small, is held on chip for the whole job, and each weight tile of $B$ is used once and discarded. Every weight byte is therefore read from DDR exactly once per job, or 21.48 MB per sentence independently of $L$. The opposite order would re-read the weights once per row tile: at $L = 128$ ($MT = 8$), 8 × 21.48 ≈ 172 MB per sentence, and each tile would need one 16-byte weight beat per cycle of computation, 16 B × 200 MHz = 3.2 GB/s, the whole bandwidth of the 128-bit input stream.

**Cost of one tile.** One output tile takes $K + 49$ cycles, as broken down in table "Cycles of one output tile". This figure is measured on the RTL of the GEMM Tile (table "GEMM Tile sequencer phases, no stalls"). Only the $K$ streaming cycles perform useful work; the other 49 cycles are a fixed overhead per tile, which is why short products such as the attention scores use the array less efficiently.

**Table: Cycles of one output tile**

| Phase | Cycles | Reason |
| --- | --- | --- |
| Stream | $K$ | One $A$ beat and one $B$ beat per step. |
| Flush | 30 | Lane 15 enters 15 steps late, then needs 15 hops to PE $(15,15)$. |
| Drain | 16 | `array_drain` reads one accumulator row per cycle. |
| Overhead | 3 | `acc_clear`, the drain start and the next command; one of them is the beat register before the skew buffers. |
| **Total** | $\mathbf{K+49}$ |  |

**Buffers.** Table "On-chip buffers" lists the on-chip storage that results from this loop order.

**Table: On-chip buffers**

| Buffer | Words × width | Memory | Purpose |
| --- | --- | --- | --- |
| `a_buffer` | $8\times1536 = 12,288\times128$ b | 6 URAM | Whole $A$ of a job. |
| `b_tile_buffer` | $2\times1536 = 3072\times128$ b | 2 URAM | Current $B$ tile + prefetched next. |
| Row scale table | $8\times512$ b | LUTRAM | $m^{row}$, $s^{row}$ per row, in `gemm_loader`. |
| Column scale + bias | $6\times128$ b per bank | URAM | COL header in the B Tile Buffer bank, double-buffered with its tile. |
| Output FIFO | $16\times513$ b | LUTRAM | Decouples drain from the DMA; one row per word, in `out_packer`. |

## Performance Budget

The tile cost of table "Cycles of one output tile" allows the compute time of the whole model to be estimated before the design runs on the board. Table "Tiles per encoder layer at $L = 128$" applies the $K + 49$ cycles per tile to the products of one encoder layer at $L = 128$, and table "Latency budget per sentence at $L = 128$" extends the result to a complete sentence.

**Table: Tiles per encoder layer at $L = 128$**

| Product | $M$ | $K$ | $N$ | MT × NT | Tiles | Cycles / tile | Cycles |
| --- | --- | --- | --- | --- | --- | --- | --- |
| QKV | 128 | 384 | 1152 | $8\times72$ | 576 | 433 | 249,408 |
| Score, $\times12$ heads | 128 | 32 | 128 | $8\times8$ | 768 | 81 | 62,208 |
| Context, $\times12$ heads | 128 | 128 | 32 | $8\times2$ | 192 | 177 | 33,984 |
| Attention dense | 128 | 384 | 384 | $8\times24$ | 192 | 433 | 83,136 |
| FFN1 | 128 | 384 | 1536 | $8\times96$ | 768 | 433 | 332,544 |
| FFN2 | 128 | 1536 | 384 | $8\times24$ | 192 | 1585 | 304,320 |
| **Layer** |  |  |  |  |  |  | **1,065,600** |

**Table: Latency budget per sentence at $L = 128$**

| Item | Latency | Note |
| --- | --- | --- |
| One layer, compute | 5.328 ms | 1,065,600 cycles at 200 MHz. |
| 12 layers, compute | 63.9 ms | 87.6 % array utilization. |
| PL engine with DMA | 71.1 ms | Assumes a beat on 50 % of cycles; target $\le$ 100 ms. |
| End to end, PS in C | $\approx$402 ms |  |
| End to end, PS in NumPy | $\approx$1.9 s |  |

The estimate shows that the PL engine needs about 71 ms per sentence, while the operators on the PS need several times longer. In the MVP, the latency is therefore bounded by the PS rather than by the PL, and a larger array would not shorten it noticeably; the array is kept at $16\times16$.

