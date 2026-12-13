---
tags: [hw, spec, op_engine, stretch]
---

# Operator Engine (Stretch Operators)

← [Hardware spec index](00%20-%20Hardware%20Index.md)

RTL: [`hw/rtl/ops/`](../../hw/rtl/ops/) · Tests: [`hw/testcases/op_engine/`](../../hw/testcases/op_engine/), [`hw/testcases/tpu_top/top_ops_test.sv`](../../hw/testcases/tpu_top/top_ops_test.sv) · Vectors and ROMs: [`model/numpy/export_ops.py`](../../model/numpy/export_ops.py)

The Operator Engine moves the four nonlinear operators of the encoder from the PS into the PL: quantization to INT8, LayerNorm, softmax and GELU. It is the stretch goal of the project (work package 6 of phase 2). The engine runs *operator jobs*, which use the same AXI4-Lite registers, the same DMA and the same two streams as the GEMM jobs; the register `OP` selects which kind of job `CTRL.START` launches.

Every operator is bit-exact with the function of the golden model that defines it, and therefore with the C operators that run on the PS today (`sw/src/ops.c`):

| `OP` | Operator | Golden model | Unit |
| --- | --- | --- | --- |
| 0 | GEMM job (unchanged) | `gemm_job.py` | [GEMM datapath](02%20-%20Architecture.md) |
| 1 | `QUANT` | `utils/int_quantize.py` `quantize`, scale by `ScaleFormat.from_peak` | `quant_unit` |
| 2 | `LAYERNORM` | `layers/int_layer_norm.py` `IntLayerNorm.normalize` | `layernorm_unit`, `rsqrt_unit` |
| 3 | `SOFTMAX` | `utils/softmax.py` `softmax_fixed`, then `utils/reciprocal.py` `reciprocal_fixed(127 E)` | `softmax_unit`, `recip_unit` |
| 4 | `GELU` | `utils/gelu.py` `gelu_fixed` | `gelu_unit` |
| 5–7 | reserved | – | `CTRL.START` is ignored |

The operators only use integer additions, multiplications, shifts, comparisons and lookup tables. The five lookup tables (Φ for GELU, $2^{-f}$ for softmax, $1/m$ for quantization, and the first guesses of $1/x$ and $1/\sqrt{x}$) are generated from the `prepare_*` functions of the golden model into `hw/rtl/ops/ops_lut_pkg.sv` by `python -m model.numpy.export_ops`; the RTL and the model therefore share a single source for every constant.

## Position in the Design

```mermaid
flowchart LR
    S["s_axis"] -->|OP = 0| LD["gemm_loader → buffers → gemm_tile → out_packer"]
    S -->|OP = 1..4| OE
    subgraph OE [op_engine]
        direction TB
        Q["quant_unit"]
        L["layernorm_unit<br/>+ rsqrt_unit"]
        X["softmax_unit<br/>+ recip_unit"]
        G["gelu_unit"]
    end
    LD -->|OP = 0| M["m_axis"]
    OE -->|OP = 1..4| M
```

`tpu_top` switches `s_axis` and `m_axis` between the GEMM datapath and the engine according to `OP`. Since `OP` can only be written while `STATUS.BUSY` = 0, the switch never changes during a job. `STATUS.BUSY`, `DONE`, `OVERFLOW` and `PROTO_ERR` and `CYCLES` combine both datapaths, and `CTRL.SOFT_RESET` resets the engine together with the GEMM datapath. Quantize, softmax and LayerNorm each own a ping-pong row buffer (`op_row_buffer`), so that one row is loaded while the previous one is processed.

## Job Registers

Three registers are added to the register map ([Register Description](03%20-%20Register%20Map.md)); like the dimension registers, they can be written only while `STATUS.BUSY` = 0.

| Offset | Name | Bits | Description |
| --- | --- | --- | --- |
| `0x20` | `OP` | 2:0 | Job type: 0 GEMM, 1 QUANT, 2 LAYERNORM, 3 SOFTMAX, 4 GELU. Reset 0. |
| `0x24` | `OP_LEN` | 10:0 | Row length $L$: 1..1536 for QUANT, SOFTMAX and GELU, 1..384 for LAYERNORM. |
| `0x28` | `OP_ROWS` | 15:0 | Number of rows $R$, 1..65535. |

`VERSION` is `0x0002_0000` for a build with the engine. Values outside the ranges above are not allowed; the result of such a job is not specified, and `CTRL.SOFT_RESET` returns the engine to idle.

## Stream Format

All operator streams use 128-bit beats of four 32-bit *lanes*: lane $l$ (bits $32l+31:32l$) of beat $b$ of a row carries element $4b+l$. A row of $L$ elements takes $\lceil L/4\rceil$ beats; lanes past the end of a row are *padding*, which the operators ignore. Codes are packed 16 per beat: code $j$ of a row is byte $j \bmod 16$ of beat $\lfloor j/16\rfloor$, and padding bytes are 0.

**Table: Operator streams (per job)**

| `OP` | Input (`s_axis`) | Output (`m_axis`), per row |
| --- | --- | --- |
| QUANT | $R$ rows of $L$ Q.16 values | $\lceil L/16\rceil$ code beats (INT8 in $[-127,127]$), then a trailer: lane 0 = $m$, lane 1 = $n$ |
| LAYERNORM | $\lceil L/4\rceil$ beats of $G_i = \gamma_i\sqrt{L}$ (Q.10, low 18 bits of each lane), $\lceil L/4\rceil$ beats of $B_i = \beta_i$ (Q.16), then $R$ rows of $L$ int32 | $\lceil L/4\rceil$ beats of Q.16 outputs, padding lanes 0 |
| SOFTMAX | $R$ rows of $L$ Q.16 scores (all keys valid) | $\lceil L/16\rceil$ code beats (in $[0,127]$), then a trailer: lane 0 = $E$ (Q.15), lane 1 = $m$, lane 2 = $n$ with $1/(127E) = m\cdot2^{-n}$ |
| GELU | $R$ rows of $L$ Q.16 values | $\lceil L/4\rceil$ beats of Q.16; every lane is converted, padding lanes included |

`s_axis_tlast` must be set on the last beat of the input of the job and `m_axis_tlast` is set on the last beat of its output, as for a GEMM job. Each output row is complete in itself, so the PS can unpack it without reordering. The trailer of SOFTMAX carries exactly the row fields of the following context job ($m^{row} = m$, $s^{row} = n - 16$), and the trailer of QUANT the scale of the row.

## Operators

### Quantize Unit (`quant_unit`)

For one row $x$ of Q.16 values the unit computes the scale and the codes of `quantize` with integers only:

$$
p = \max_i |x_i|,\qquad s = 132105\,p\quad(132105 = \lceil 2^{24}/127\rceil),
$$
$$
n = \max\{k \in [0,31] : s \le 127\cdot 2^{40-k}\},\qquad m = \lceil s / 2^{40-n}\rceil,
\qquad c_i = \operatorname{clip}\big(\operatorname{rshift}(x_i\cdot R[m],\,38-n),\,\pm127\big),
$$

where $R[m] = \operatorname{round}(2^{22}/m)$ is a 128-entry ROM and $\operatorname{rshift}(v,s) = (v+2^{s-1}) \gg s$. A row of zeros gives $m = 1$, $n = 31$. When even $n = 0$ does not fit ($p$ above about $1.06\cdot10^9$, i.e. 16 200 in Q.16) the golden model raises an error; the unit pulses `overflow` and the codes of that row are not specified.

The peak comes from the maximum and the minimum that the row buffer computes while it stores the row ($p = \max(\max_i x_i, -\min_i x_i)$). A *scale engine* then derives $n$ with 32 parallel comparisons, $m$ with one rounding-up shift and $R[m]$ from the ROM, in 9 cycles, and queues the trailer. It works on the banks in commit order and runs one row ahead of the *pass*, which reads the row once, one beat per cycle, through the code pipeline: buffer read (2) – $x\cdot R[m]$ (2, DSP) – rounding – shift – clip – pack. Code beats go into a 32-beat FIFO with credit, so the pipeline never stops; the output takes code beats and trailers in row order.

### Softmax Unit (`softmax_unit`, `recip_unit`)

For one row $z$ of scores, with $t_j = z_{\max} - z_j \ge 0$:

$$
w_j = \operatorname{rshift}(\min(t_j, 2^{20})\cdot 47274,\ 15),\qquad
e_j = \begin{cases} X[\operatorname{rshift}(w_j \bmod 2^{16},\,8)] \gg \lfloor w_j/2^{16}\rfloor & \lfloor w_j/2^{16}\rfloor < 16\\ 0 & \text{otherwise}\end{cases}
$$
$$
c_j = \operatorname{rshift}(127\,e_j,\ 15),\qquad E = \textstyle\sum_j e_j,
$$

with $47274 = \log_2 e$ in Q.15 and $X[k] = 2^{-k/256}$ in Q.15 (257 entries). Clamping $t$ to $2^{20}$ (16 in Q.16) does not change the result, since any $t \ge 2^{20}$ already gives an exponent of at least 22 and $e = 0$; it keeps the product within one DSP slice. $E \ge 2^{15}$ because the maximum contributes $e = 2^{15}$.

The pipeline reads one beat per cycle: read (2) – $t$ – $t\cdot47274$ (2, DSP) – rounding – index – ROM – shift – code and beat sum – pack. At the end of a row, `recip_unit` computes $1/(127E)$ as $m\cdot2^{-n}$ exactly as `reciprocal_fixed` (leading one, normalisation to $[2^{16},2^{17})$, 256-entry ROM, one Newton step; 7 stages). Its result leaves after the codes of the next row may have started, so trailers have their own FIFO and the output interleaves them in row order.

### LayerNorm Unit (`layernorm_unit`, `rsqrt_unit`)

For one row $x$ of $L$ int32 values:

$$
d_i = L x_i - \textstyle\sum_k x_k,\quad
sh = \max(0, \operatorname{bitlen}(\max_i|d_i|) - 17),\quad
e_i = d_i \gg sh,\quad Q = \textstyle\sum_i e_i^2,
$$
$$
y\cdot2^{-n} = 1/\sqrt{Q},\quad
\nu_i = \operatorname{clip}\big(\operatorname{rshift}(e_i y,\ n-17),\ \pm(2^{17}-1)\big),\quad
o_i = \operatorname{rshift}(\nu_i G_i,\ 11) + B_i .
$$

The maximum of $|d_i|$ comes from the row statistics without a pass: $\max_i|d_i| = \max(L\max x - \sum x,\ \sum x - L\min x)$. Per row the unit runs CONST (4 cycles: $sh$), PASS A (reads the row, accumulates $Q$ in 48 bits), RSQRT (`rsqrt_unit`, 9 stages: leading one rounded down to even, normalisation to $[2^{16},2^{18})$, 768-entry ROM, one Newton step) and PASS B (reads the row again, computes $o_i$; $G$ and $B$ are read from two parameter memories at the same beat address). A constant row has $Q = 0$; the rsqrt is then taken of 1 as in the golden model, every $e_i$ is 0 and the output is $B$. The input is int32, as on the PS (the golden model allows the 33-bit residual sum; the C operators and the engine take the int32 residual stream). An output that does not fit 32 bits gives an `overflow` pulse.

### GELU Unit (`gelu_unit`)

$$
a = \operatorname{clip}(\operatorname{rshift}(x, 10) + 512,\ 0,\ 1023),\qquad y = \operatorname{rshift}(x\cdot\Phi[a],\ 15),
$$

with $\Phi$ the standard normal CDF on $[-8,8)$ in steps of $2^{-6}$, in Q.15 (1024 entries). Since $0\le\Phi\le 2^{15}$, $|y| \le |x|+1$ and the result always fits 32 bits. Four lanes run in parallel through a 6-stage pipeline (rounding, clip, ROM, two DSP stages, rounding shift) into a 16-beat FIFO with credit.

### Row Buffer (`op_row_buffer`)

The row buffer stores one row in each of two banks of $\lceil L_{\max}/4\rceil$ beats (block RAM) and computes, over the valid lanes only, the sum, the maximum and the minimum of the row while it stores it (load pipeline of four stages: accept, lane pairs, accumulate, commit). When the last beat has been reduced, the bank is *committed* with these statistics and the next row goes to the other bank. The operator reads a committed bank as often as it needs (read latency 2), then *releases* it; banks are committed and released in order. A second port (`st_sel`) shows the state and statistics of either bank, so that an operator can prepare the constants of the next row in advance. The first beat of a row is accepted only when its bank is free and no commit is in flight, which costs at most three input cycles per row.

## Interface

**Table: Operator Engine ports**

| Name | Dir. | Width | Description |
| --- | --- | --- | --- |
| `QU_LEN_MAX`, `SM_LEN_MAX`, `LN_LEN_MAX` | – | – | Longest row of each operator: 1536, 1536, 384. |
| `clk`, `rst_n` | in | 1 | Clock; synchronous active-low reset (datapath reset of `tpu_top`). |
| `start` | in | 1 | One cycle; latches `op`, `len`, `rows` (only for `op` 1..4). |
| `op`, `len`, `rows` | in | 3, 11, 16 | `OP`, `OP_LEN`, `OP_ROWS`. |
| `busy` | out | 1 | From `start` to the last output beat. |
| `done`, `overflow` | out | 1 | One-cycle events: last output beat taken; a row overflowed. |
| `proto_err` | out | 1 | `s_tlast` was not on the last input beat; held until the next `start`. |
| `s_t*` | – | – | AXI4-Stream slave, 128 bits, `tlast`. |
| `m_t*` | – | – | AXI4-Stream master, 128 bits, `tlast`. |

Each unit has a valid/ready input of 128-bit beats, a valid/ready output of 128-bit beats and the row length `len`; `layernorm_unit` has in addition a write port for its parameters (`par_wr_en`, `par_wr_sel`, `par_wr_addr`, `par_wr_data`), and `quant_unit` and `layernorm_unit` an `overflow` pulse.

## Functional Requirements

**Table: Operator Engine functional requirements**

| ID | Requirement |
| --- | --- |
| OE1 | Reset: idle, `busy`, `done`, `overflow`, `proto_err`, `s_tready`, `m_tvalid` = 0; a reset in the middle of a job empties every unit. |
| OE2 | `start` latches `op`, `len`, `rows`; `busy` stays 1 until the last output beat is taken, then `done` pulses once. |
| OE3 | The input stream follows table "Operator streams"; LAYERNORM parameters come first; padding lanes have no effect. |
| OE4 | The output stream follows table "Operator streams", in row order; no beat is lost, repeated or reordered for any pattern of `s_tvalid` and `m_tready`. |
| OE5 | With `s_tvalid` and `m_tready` always 1, the cycles per row stay within the bounds of table "Throughput". |
| OE6 | `s_tlast` on any beat but the last, or missing on the last, sets `proto_err` until the next `start`; the job still runs by count and its results are complete. |
| OE7 | Each row whose result is out of range (QU4, LN5) gives one `overflow` pulse; the other rows are exact. |
| RB1 | Rows alternate between the two banks, in order; a bank is never written before it has been released. |
| RB2 | Sum, maximum and minimum are taken over the valid lanes only. |
| RB3 | A bank is committed with its statistics after its last beat; the first beat of the next row waits for a free bank and no commit in flight. |
| RB4 | One beat per cycle within a row, at most three idle input cycles between rows. |
| RB5 | Back-pressure from the operator holds the input; no beat is lost. |
| RB6 | Read data follows `rd_en` by two cycles; `st_sel` shows the full flag and statistics of either bank. |
| QU1 | The scale is `ScaleFormat.from_peak` of the row: $m\in[1,127]$, $n\in[0,31]$; a zero row gives $m = 1$, $n = 31$. |
| QU2 | Codes and scale equal `quantize` of the golden model bit for bit. |
| QU3 | Output per row: $\lceil L/16\rceil$ code beats, padding bytes 0, then the trailer $\{m, n\}$. |
| QU4 | A peak for which no $n$ fits gives an `overflow` pulse (codes not specified). |
| QU5 | Long rows: one input beat per cycle; short rows: limited by the two banks (table "Throughput"). |
| QU6 | The scale of the next row is computed while the current row is read. |
| SM1 | Codes are in $[0, 127]$; the maximum of the row has code 127. |
| SM2 | Codes and $E$ equal `softmax_fixed` of the golden model bit for bit. |
| SM3 | Output per row: $\lceil L/16\rceil$ code beats, padding bytes 0, then the trailer $\{E, m, n\}$. |
| SM4 | Scores more than 16 below the maximum ($t\ge2^{20}$) give $e = 0$, for any int32 scores. |
| SM5 | $m$, $n$ equal `reciprocal_fixed(127 E)` (Q.15) bit for bit. |
| SM6 | $\lceil L/4\rceil$ + 3 to 5 cycles per row. |
| LN1 | $G$ (18 bits) and $B$ are loaded at the start of every LAYERNORM job and used for all its rows. |
| LN2 | Outputs equal `IntLayerNorm.normalize` of the golden model bit for bit for int32 inputs. |
| LN3 | A constant row gives $B$. |
| LN4 | The rsqrt equals `rsqrt_fixed` bit for bit. |
| LN5 | An output beyond 32 bits gives an `overflow` pulse (that row not specified). |
| LN6 | $2\lceil L/4\rceil$ + about 65 cycles per row. |
| LN7 | Padding lanes of the output are 0. |
| GE1 | Every lane of every beat is converted, padding lanes included. |
| GE2 | Outputs equal `gelu_fixed` bit for bit for any int32 input. |
| GE3 | One beat (four values) per cycle. |
| GE4 | Back-pressure holds the input through the credit of the output FIFO; no value is lost. |

## Throughput

Table "Throughput" gives the cycles per row measured by `oe_throughput_test` with `s_tvalid` and `m_tready` always 1 (200 MHz: 5 ns per cycle). Each operator accepts one input beat per cycle within a row.

**Table: Throughput**

| Operator | $L$ | Input beats per row | Cycles per row | Limited by |
| --- | --- | --- | --- | --- |
| GELU | 384 | 96 | 96.5 | input, one beat per cycle |
| QUANT | 1536 | 384 | 490.2 (4 rows, incl. loading the first) | input; about 394 in steady state |
| QUANT | 32 | 8 | 15.3 | two banks: load + scale + pass per bank |
| SOFTMAX | 128 | 32 | 36.7 | input + idle cycles of the row buffer between rows |
| SOFTMAX | 32 | 8 | 11.5 | idem |
| LAYERNORM | 384 | 96 | 269.5 (8 rows, incl. loading the first) | two passes + rsqrt + pipeline drain |

For one sentence of 128 tokens this gives, per layer, about 0.17 ms for each of the two LayerNorms, 0.24 ms for the per-head quantization of $Q$ and $K$, 0.28 ms for the softmax of the 12 heads and 0.25 ms for the GELU of the FFN; with the other quantizations, about 324 000 cycles or 1.6 ms per layer (estimates from the cycle counts × 5 ns; DMA set-up and data moves between jobs not included).

## Verification

The tests in `hw/testcases/op_engine/` (T20) drive the engine directly and check every output beat against SystemVerilog models of the four operators, which follow the formulas above with 64-bit integers and share only the ROM contents with the RTL. Padding lanes of the input carry random values.

- `oe_vector_test` runs rows exported from the golden model by `model/numpy/export_ops.py` (913 GELU values, 60 QUANT rows and 60 SOFTMAX rows of 1 to 1536 elements, 8 LAYERNORM parameter sets of 2 to 384 elements with 7 rows each, including zero rows, constant rows, outliers and the full int32 range). Each NumPy result must equal both the SV model and the RTL.
- `oe_random_test`, `oe_backpressure_test`: random jobs of every operator, length and row count, with random and sparse `s_tvalid` and `m_tready`.
- `oe_throughput_test` (OE5), `oe_proto_test` (OE6), `oe_overflow_test` (OE7, QU4, LN5), `oe_reset_test` (OE1).

`top_ops_test` (T21) runs operator jobs through `tpu_top` as the PS does (`OP`, `OP_LEN`, `OP_ROWS`, `CTRL.START`, AXIS), checks `STATUS`, `irq` and `CYCLES`, switches back to a GEMM job, checks that a reserved `OP` is ignored, and soft-resets an engine in the middle of a LayerNorm job. `axil_regs` tests (T19) cover the three new registers.

Of 9 injected bugs (softmax rounding constant, quantize padding mask, row-buffer minimum of padding lanes, rsqrt rounding, reciprocal exponent, quantize shift, `tlast` check, a LayerNorm constant-row path and a GELU table bound) the 7 that change a result are caught; the other two are equivalent mutants (with $Q = 0$ every $e_i$ is already 0, and $\Phi[1022] = \Phi[1023]$).

## Implementation Results

Post-route at 200 MHz on `xck26-sfvc784-2LV-c`, out of context (reports in `hw/synth/reports/<block>/`; every block in the [Hardware spec index](00%20-%20Hardware%20Index.md#synthesis-results)). The engine alone meets timing with WNS 0.519 ns (WHS 0.010 ns, WPWS 1.738 ns, no failing endpoint) and uses 6 383 LUTs, 4 507 FFs, 51 DSP slices and 15.5 BRAM tiles. The whole `tpu_top` with the engine meets 200 MHz with WNS 0.459 ns and WHS 0.002 ns, and uses 20 569 LUTs (17.6 %), 18 217 FFs (7.8 %), 355 DSP slices (28.4 %), 15.5 BRAM tiles (10.8 %) and 8 URAM (12.5 %); its critical path is the `len * max` product of the LayerNorm row constants. Two changes were made for timing margin after the first run of `op_engine` (WNS 0.330 ns): the row buffer commits its statistics one stage later, from registers instead of the comparison chain, and the LayerNorm keeps a local copy of `len` next to its DSP slices. Neither changes a result; the row buffer costs one more idle input cycle per row.

These are timing checks for the target FPGA, not tests on the board: the engine has not run on the KV260 yet.
