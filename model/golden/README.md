# Integer NumPy model of the FPGA

This folder simulates, **bit for bit**, how the FPGA (KV260) computes the sentence embedding and
the RAG score of MiniLM (`paraphrase-multilingual-MiniLM-L12-v2`, weights taken from the float32
`pretrained/paraphrase-multilingual-MiniLM-L12-v2/onnx/model.onnx`). This model is the reference model (golden model) for the RTL.

- **At run time only integer operations are used:** add, subtract, multiply, bit shift, compare,
  table lookup (LUT/ROM).
- **Not used:** division, square root, `exp`, `erf`, floating point. These appear only in the
  **offline** preparation step (the `prepare_*` functions, `quantize_weight`, the `__init__` of
  each layer) to build constants and lookup tables.
- Every run-time tensor has an **explicitly declared bit width**, like a register on the FPGA.

A more detailed derivation of the formulas is in
[docs/integer_arithmetic.md](../../docs/integer_arithmetic.md).

## Contents

1. [Hardware data types (`hwtypes/`)](#1-hardware-data-types-hwtypes)
2. [Number storage](#2-number-storage)
3. [Quantization](#3-quantization)
4. [Overall computation flow](#4-overall-computation-flow)
5. [Embedding](#5-embedding)
6. [Linear (matrix multiplication)](#6-linear-matrix-multiplication)
7. [Self-attention and softmax](#7-self-attention-and-softmax)
8. [Residual addition](#8-residual-addition)
9. [LayerNorm](#9-layernorm)
10. [GELU](#10-gelu)
11. [Mean pooling](#11-mean-pooling)
12. [RAG score: cosine](#12-rag-score-cosine)
13. [rsqrt and reciprocal](#13-rsqrt-and-reciprocal)
14. [Registers and LUTs](#14-registers-and-luts)
15. [Accuracy](#15-accuracy)
16. [Running and testing](#16-running-and-testing)

---

## 1. Hardware data types (`hwtypes/`)

Every run-time number is a `Fixed` (array) or a `Scale` object, never a bare `int64` array. This
way each operation knows how many bits its result needs, and every register is checked for
overflow.

| File | Content |
|---|---|
| [`hwtypes/fixed.py`](hwtypes/fixed.py) | `Fixed`, predefined types, `where`, `leading_one` |
| [`hwtypes/scale.py`](hwtypes/scale.py) | `ScaleFormat`, `Scale`, `QTensor` |

### 1.1. `Fixed`: integer array with a register format

```python
Fixed(raw, bits, frac=0, signed=True, overflow="error", name=None)
```

| Attribute | Meaning |
|---|---|
| `raw` | Integer value (stored as `np.int64` so that NumPy does not overflow) |
| `bits` | Register width, including the sign bit (1..63) |
| `signed` | Signed (two's complement) or unsigned |
| `frac` | Number of fractional bits: real value $= \text{raw} \cdot 2^{-\text{frac}}$ |

The format is only attached information. Every operation works on `raw`, exactly as the RTL works
on bits.

**Creating values:**

| How | When |
|---|---|
| `Fixed(raw, bits, frac, signed)` | An integer value is already available |
| `Fixed.from_float(x, bits, frac)` | Offline: round a real number to the nearest code (bias, gamma, beta) |
| `Fixed.const(v)` | A constant (literal), with the smallest width that fits the value |
| `x.to_float()` | Only for debugging and printing traces |

**Predefined types** (created with `fixed_type(name, bits, frac, signed)`):

| Type | Format |
|---|---|
| `Int8`, `Int16`, `Int32` | signed, 8 / 16 / 32 bits, `frac = 0` |
| `UInt8` | unsigned 8 bits |
| `Q16` | signed 32 bits, `frac = 16`: the format of the residual stream |

```python
from model.golden.hwtypes import Int8, Q16, fixed_type

a = Int8([100, -50])
x = Q16.from_float([1.5, -0.25])         # raw = [98304, -16384]
UInt5 = fixed_type("UInt5", 5, signed=False)
```

### 1.2. Operations and width rules

Operations are overloaded following HDL rules: **the result always has enough bits and is never
truncated implicitly**.

| Operation | Result width | Result `frac` |
|---|---|---|
| `a + b`, `a - b` | 1 bit wider than the widest operand | both sides must be equal, otherwise an error |
| `-a`, `abs(a)` | 1 more bit / unchanged (`abs` returns unsigned) | unchanged |
| `a * b` | `a.bits + b.bits` | `a.frac + b.frac` |
| `a @ b` (MAC over $K$ elements) | `a.bits + b.bits` $+ \lceil \log_2 K \rceil$ | summed |
| `a.sum(axis)` over $n$ elements | `bits` $+ \lceil \log_2 n \rceil$ | unchanged |
| `a.max()`, `a.min()` | unchanged | unchanged |

Example: `Int8 * Int8` gives 16 bits; `Int8 @ Int8` with $K = 384$ gives $8 + 8 + 9 = 25$ bits.

**Mixing signed and unsigned:** the result is signed if either operand is signed; a $u$-bit
unsigned number counts as a $(u + 1)$-bit signed number when added to a signed one.

**Python constants** (`int` or integer NumPy arrays) are treated like HDL literals: in addition
and subtraction they take the `frac` of the other operand; in multiplication they are integers
(`frac = 0`).

If the width given by the rules exceeds 63 bits (the limit of `int64`), `Fixed` uses the actual
width of the data. If the data really needs more than 63 bits, it raises `OverflowError`.

### 1.3. Bit shifts

| Operation | Meaning | `frac` |
|---|---|---|
| `a >> k`, `a << k` | Raw bit shift (right shift is arithmetic, rounds down) | **unchanged** |
| `a.round_shift(k)` | Right shift **rounding half up**; $k < 0$ is a left shift | `frac - k` |
| `a.floor_shift(k)` | Right shift rounding down; $k < 0$ is a left shift | `frac - k` |
| `a & mask` | Keep the low bits (mask is a non-negative literal) | unchanged |

`round_shift` and `floor_shift` are used to **change the Q format**: shifting by $k$ bits keeps
the real value and only loses precision, so `frac` drops by $k$. When the shift amount `k` is an
array (each element shifted differently), the result's `frac=` must be passed, because no common
`frac` can be inferred.

$$
\operatorname{round\_shift}(x, k) =
\begin{cases}
\left(x + 2^{k-1}\right) \gg k & k > 0 \\
x & k = 0 \\
x \ll (-k) & k < 0
\end{cases}
$$

Example: `Q16 * (Q.15)` gives `frac = 31`; `.round_shift(15)` brings it back to `frac = 16`.

### 1.4. Declaring a register: `resize`

```python
acc = (x.codes @ w.codes).resize(32, name="accumulator")
```

`resize(bits, signed=None, overflow="error", name=None)` is where **a register is declared** on
the FPGA. If the data does not fit:

| `overflow` | Behavior |
|---|---|
| `"error"` (default) | Raises `OverflowError`, with the register name and the number of bits actually needed |
| `"wrap"` | Drops the high bits (two's-complement overflow) |
| `"saturate"` | Saturates to the largest/smallest value |

In addition, `with_frac(f)` changes how `frac` is interpreted without changing any bit, and
`required_bits()` tells how many bits the current data really needs.

### 1.5. Small logic blocks

| Function | Matching hardware |
|---|---|
| `x.clip(lo, hi)` | Saturation; the width shrinks to fit $[lo, hi]$ |
| `where(cond, a, b)` | Multiplexer |
| `leading_one(x)` | Priority encoder: number of bits needed to represent $x \ge 0$ |
| `lut[address]` | ROM/LUT read; `address` is a `Fixed`, out of range raises `IndexError` |
| `x.max(axis, where=mask)` | Comparator tree, skipping masked elements |

### 1.6. `Scale`: factor $m \cdot 2^{-n}$

Every scale factor has the form $S = m \cdot 2^{-n}$ with unsigned integers $m$, $n$. Multiplying
by $S$ in hardware needs only **one multiplier** (by $m$) and **one shifter** (by $n$).

**`ScaleFormat(m_bits=7, n_bits=5)`** declares the width of the two fields and can be changed
freely:

| Attribute / function | Meaning |
|---|---|
| `m_max`, `n_max` | $2^{m\_bits} - 1$, $2^{n\_bits} - 1$ (127 and 31 by default) |
| `scale(m, n)` | Creates a `Scale`, checking that both fields fit the format |
| `from_float(s)` | Offline: chooses $(m, n)$ for a real number $s$ (section 3.1) |
| `from_peak(peak, code_max)` | At run time, integers only: chooses $(m, n) \approx \text{peak} / \text{code\_max}$ (section 3.2) |

**`Scale(m, n)`** has two `Fixed` fields, shaped to broadcast against tensors:

| Operation | Meaning |
|---|---|
| `S1 * S2` | $m = m_1 m_2$, $n = n_1 + n_2$; keeps all bits, no rounding |
| `S.rescale(value, frac)` | $\text{value} \cdot m \cdot 2^{-n}$, result in Q.`frac`: **one multiplication, one rounded shift** |
| `S[idx]`, `S.swapaxes(...)` | Row selection, axis swap, as for arrays |
| `S.pack()` | Packs $\{m, n\}$ into one word of $m\_bits + n\_bits$ bits (12 bits by default) |
| `Scale.const(m, n)` | A constant, for example $1/\sqrt{32} \approx$ `Scale.const(5793, 15)` |
| `S.to_float()` | Only for debugging |

### 1.7. `QTensor`

`QTensor(codes, scale)` is the pair of **integer codes** (`Fixed`, usually INT8) and their
**scale**: real value $\approx \text{codes} \cdot m \cdot 2^{-n}$. `dequantize()` is only for
debugging.

### 1.8. Example: one element of `Linear`

```python
from model.golden.hwtypes import Fixed, Scale

acc = Fixed.const(-26375)                         # INT8 x INT8 MAC sum
scale = Scale.const(76, 12) * Scale.const(80, 16) # S_x * S_w -> m = 6080, n = 28
y = scale.rescale(acc, frac=16)                   # (-26375 * 6080) >> 12 = -39150, Q.16
y.to_float()                                      # -0.5974
```

---

## 2. Number storage

### 2.1. Two kinds of tensors

| Kind | Format | Used for |
|---|---|---|
| **Wide** | `Q16`: signed 32 bits, 16 fractional bits | Residual stream, `Linear` outputs, LayerNorm, GELU, pooling, bias, beta |
| **Narrow** | `QTensor`: INT8 codes $[-127, 127]$ + `Scale` $m \cdot 2^{-n}$ | **Only** as inputs of matrix multiplications (systolic array) |

All wide tensors share the unit $2^{-16}$, so residual addition is plain integer addition. Narrow
tensors appear only right before each matrix multiplication, and the result is converted back to
Q.16 right after it.

INT8 codes are **symmetric**: $[-127, 127]$ is used and $-128$ dropped, so that $|x|$ always fits
in 7 bits with no asymmetric case.

### 2.2. Scale: 7 + 5-bit format

$$
S = m \cdot 2^{-n}, \qquad m \in [1, 127]\ (7 \text{ bits}), \quad n \in [0, 31]\ (5 \text{ bits})
$$

$n$ needs 5 bits because per-channel weight scales are typically $10^{-3}$–$10^{-4}$, smaller than
$2^{-15}$. With only 4 bits for $n$ ($n \le 15$), $m$ would be left with a few units and lose
precision. On MiniLM, $n$ of the `Linear` weights is in 11..18, and of the word embedding table in
14..22.

The scale is chosen to make $m$ as large as possible; for every MiniLM weight $m \in [64, 127]$,
so all 7 bits are always significant.

### 2.3. Weights and constants (computed offline)

| Data | Stored as | Scale shape |
|---|---|---|
| `Linear` weight $(K, \text{out})$ | `QTensor`: INT8 + scale **per column** (output channel) | $(1, \text{out})$ |
| Embedding tables (word, position, token type) | `QTensor`: INT8 + scale **per row** | $(V, 1)$ |
| `Linear` bias | `Fixed` Q.16, 32 bits, one value per output channel | — |
| LayerNorm $\gamma$ | $G = \gamma \sqrt{384}$ in Q.10, 18 bits | — |
| LayerNorm $\beta$ | Q.16, 32 bits | — |
| $1/\sqrt{32}$ | `Scale.const(5793, 15)` | — |
| $\log_2 e$ | Q.15: 47274 | — |
| LUTs (exp2, GELU, rsqrt, reciprocal, $1/m$) | unsigned `Fixed`, see section 14 | — |

The bias is **not** quantized with the accumulator scale as in usual INT8 schemes. Reason: the
input scale changes per token at run time, so the bias cannot be precomputed at scale $S_x S_w$.
Instead, the bias is added **after** the result has been converted to Q.16.

### 2.4. Boundary with the software

Inside the model, everything is `Fixed`. At the outer edge:

- `SentenceEmbeddingModel.__call__` returns a **raw `np.int32` array**, in Q.16, shape
  $(B, 384)$.
- `cosine_fixed(a, b)` takes raw Q.16 arrays or `Fixed`, and returns a **raw `np.int32` array**
  in Q.15.

---

## 3. Quantization

Code: [`utils/int_quantize.py`](utils/int_quantize.py), [`hwtypes/scale.py`](hwtypes/scale.py).

### 3.1. Weights (offline, `quantize_weight`)

Each slice (one weight column, or one embedding table row) has its own scale. Choose the largest
$n$ for which $m$ fits in 7 bits, and **round $m$ up**:

$$
s = \frac{\max |W_{:,j}|}{127}, \qquad
n_j = \max\left\{ n \le 31 \;\middle|\; \lceil s \cdot 2^{n} \rceil \le 127 \right\}, \qquad
m_j = \left\lceil s \cdot 2^{n_j} \right\rceil
$$

$$
W_{q,kj} = \operatorname{clip}\!\left(\operatorname{rint}\!\left(\frac{W_{kj}}{m_j 2^{-n_j}}\right), -127, 127\right)
$$

Rounding $m$ up guarantees $m_j 2^{-n_j} \ge s$, so the largest element gets a code $\le 127$: no
element is clipped, and the error is always $\le \tfrac{1}{2}$ step.

### 3.2. Activations (at run time, `quantize`)

The input is a `Fixed` (usually Q.16). Each row (token) has its own scale. Everything is integer.

1. **Find the peak:** $P = \max_k |x_k|$.
2. **Divide by 127 with a multiplication** (`ScaleFormat.from_peak`): multiply by the constant
   $R = \lceil 2^{24} / 127 \rceil = 132\,105$, giving $P \cdot R \approx (P / 127) \cdot 2^{24}$.
3. **Choose $n$:** form all 32 candidates $m(n) = \lceil P \cdot R \cdot 2^{n - 40} \rceil$ (right
   shift rounding up), then take the largest $n$ with $m(n) \le 127$, like a priority encoder. If
   $P = 0$ then $m = 1$, $n = 31$.
4. **Compute the codes** $x / S$ without dividing: look up the reciprocal ROM
   $\mathrm{RECIP}[m] = \operatorname{round}(2^{22}/m)$ (128 entries, 23 bits), then

$$
x_{q,k} = \operatorname{clip}\!\Big(\operatorname{round\_shift}\!\left(x_k \cdot \mathrm{RECIP}[m],\ 22 + 16 - n\right),\ -127,\ 127\Big)
$$

The product $x_k \cdot \mathrm{RECIP}[m]$ is $32 \times 23$ bits, about 55 bits. This is the widest
multiplication of the whole model; the RTL should narrow it (see the notes in section 14).

`quantize(x, axis, scale_format=..., code_bits=...)` allows trying other formats, for example
`ScaleFormat(m_bits=5, n_bits=4)` with 6-bit codes.

### 3.3. Along which axis the scale runs

| Tensor | Scale per | Shape of $(m, n)$ |
|---|---|---|
| `Linear` weight | column (output channel) | $(1, \text{out})$ |
| Embedding table | row (token ID) | $(V, 1)$ |
| `Linear` input | token | $(B, L, 1)$ |
| $Q$, $K$ | token × head | $(B, H, L, 1)$ |
| $V$ | channel × head | $(B, H, 1, D)$ |

Rule: the scale must be **outside the sum** of the matrix multiplication. For $XW$, the sum runs
over $k$, so the scale may depend on row $i$ of $X$ and column $j$ of $W$. For the context $PV$,
the sum runs over tokens, so $V$ must have a per-channel scale, not a per-token one.

Why per-token and per-channel scales instead of one scale for the whole tensor: transformer
activations have a few very large outlier channels. With one shared scale, normal values use only
a few INT8 levels (cosine only 0.85 against PyTorch). With separate scales, cosine rises to 0.998.

### 3.4. Converting the result to Q.16: why multiplying by $m$ and shifting by $n$ is enough

An INT8 × INT8 accumulator has the unit $S_x S_w = (m_x m_w) \cdot 2^{-(n_x + n_w)}$.
`Scale.rescale` does two things:

| Step | Integer | One unit equals |
|---|---|---|
| After MAC | `acc` | $m_x m_w \cdot 2^{-(n_x + n_w)}$ |
| Multiply by $m_x m_w$ | `acc · m` | $2^{-(n_x + n_w)}$: only a power of 2 left |
| Right shift by $n_x + n_w - 16$ | `y` | $2^{-16}$, i.e. Q.16 |

The multiplication by $m$ is exact (integer). The only error is the shift, at most ½ LSB of Q.16.
The bias (also Q.16) is then added directly.

---

## 4. Overall computation flow

```mermaid
flowchart TD
    TOK[Tokenizer] --> EMB["BertEmbeddings<br/>INT8 tables (per-row scale) → Q.16<br/>word + position + token_type → IntLayerNorm"]
    EMB --> ENC
    subgraph ENC ["EncoderLayer × 12 (residual Q.16)"]
        direction TB
        QKV["per-token quantization → Q, K, V = Linear<br/>INT8 × INT8 → Q.16"] --> SC["QKᵀ INT8, 1/√32 folded into the scale → z Q.16"]
        SC --> SM["softmax: 2^-w by LUT, codes 0..127, sum E"]
        SM --> CTX["P·V INT8, times 1/(127E) → Q.16"]
        CTX --> AO["dense + residual → IntLayerNorm"]
        AO --> FF1["dense1 → GELU = x·Φ(x) (LUT)"]
        FF1 --> FF2["dense2 + residual → IntLayerNorm"]
    end
    ENC --> POOL["MeanPooling: sum × 1/c → Q.16 (B, 384)"]
    POOL --> SCORE["cosine_fixed → score Q.15"]
```

| Step | File |
|---|---|
| Data types | `hwtypes/fixed.py`, `hwtypes/scale.py` |
| Quantization | `utils/int_quantize.py` |
| Embedding | `layers/bert_embedding.py` |
| `Linear` | `layers/linear.py` |
| Self-attention, softmax | `layers/self_attention.py`, `utils/softmax.py` |
| Attention output, FFN, GELU | `layers/attention_output.py`, `layers/feed_forward.py`, `utils/gelu.py` |
| LayerNorm | `layers/int_layer_norm.py` |
| Pooling | `layers/mean_pooling.py` |
| Cosine score | `utils/similarity.py` |
| rsqrt, reciprocal | `utils/rsqrt.py`, `utils/reciprocal.py` |
| Whole model | `model.py`; ONNX reading: `weights.py`; constants: `config.py` |

Notation in the following sections: $N = 384$ (hidden), $H = 12$ heads, $D = 32$ dimensions per
head, $F = 1536$ (FFN), $L \le 128$ tokens. $[x]$ is the Q.16 value of $x$.

---

## 5. Embedding

Code: [`layers/bert_embedding.py`](layers/bert_embedding.py).

- **Offline:** the three tables (word $250\,037 \times 384$, position $512 \times 384$, token type
  $2 \times 384$) are quantized to INT8, one scale per row (section 3.1).
- **At run time:** read one row of INT8 codes and the scale of that row, convert to Q.16:

$$
[e_k] = \operatorname{round\_shift}\!\left(q_k \cdot m,\ n - 16\right)
\qquad (\texttt{table.scale[ids].rescale(table.codes[ids], 16)})
$$

The multiplication is $8 \times 7$ bits. The three vectors are then added (Q.16, plain addition)
and passed through LayerNorm:

$$
[x] = [e_{\text{word}}] + [e_{\text{pos}}] + [e_{\text{type}}]
$$

The position ID is a counter $0, 1, \dots, L-1$.

---

## 6. Linear (matrix multiplication)

Code: [`layers/linear.py`](layers/linear.py).

$$
y_{ij} = \sum_{k=1}^{K} x_{ik} W_{kj} + b_j, \qquad K \in \{384, 1536\}
$$

Substitute $x_{ik} \approx x_{q,ik} S_{x,i}$ (per-token scale) and $W_{kj} \approx W_{q,kj} S_{w,j}$
(per-column scale). Both scales are outside the sum:

$$
y_{ij} \approx S_{x,i} S_{w,j} \underbrace{\sum_{k} x_{q,ik} W_{q,kj}}_{\mathrm{acc}_{ij}} + b_j
$$

**Steps:**

1. `quantize(x)`: INT8 codes + per-token scale (section 3.2).
2. **The systolic array does INT8 MAC only:** $\mathrm{acc} = x_q W_q$, 32-bit register (in
   practice $|\mathrm{acc}| \le 1536 \cdot 127^2 < 2^{25}$).
3. **Convert to Q.16 and add the bias:**

$$
[y_{ij}] = \operatorname{round\_shift}\!\Big(\mathrm{acc}_{ij} \cdot (m_{x,i}\, m_{w,j}),\ n_{x,i} + n_{w,j} - 16\Big) + [b_j]
$$

```python
output = (x.scale * self.weight.scale).rescale(accumulator, FRAC_BITS) + self.bias
```

| Signal | Width |
|---|---|
| $x_q$, $W_q$ | 8 bits |
| $\mathrm{acc}$ | 32-bit register (data $\le 26$ bits) |
| $m_x m_w$ | 14 bits |
| $\mathrm{acc} \cdot m_x m_w$ | $\le 40$ bits |
| $[y]$ | 32-bit register, Q.16 |

In self-attention, $Q$, $K$, $V$ share **one** quantization of the input (`forward_quantized`).

---

## 7. Self-attention and softmax

Code: [`layers/self_attention.py`](layers/self_attention.py), [`utils/softmax.py`](utils/softmax.py).

$$
\operatorname{Attention}(Q, K, V) = \operatorname{softmax}\!\left(\frac{Q K^\top}{\sqrt{D}} + M\right) V
$$

### 7.1. Q, K, V

Three `Linear` operations give $[Q], [K], [V]$ in Q.16, split into 12 heads, then quantized again:
$Q$ and $K$ per token, $V$ per channel (section 3.3).

### 7.2. Attention scores

$$
\mathrm{sacc}_{ij} = \sum_{d=1}^{32} Q_{q,id}\, K_{q,jd}, \qquad |\mathrm{sacc}| \le 32 \cdot 127^2 < 2^{19}
\quad \text{(20-bit register)}
$$

The constant $1/\sqrt{32}$ is folded into the scale as `Scale.const(5793, 15)`
($5793 = \operatorname{round}(2^{15}/\sqrt{32})$):

$$
[z_{ij}] = \operatorname{round\_shift}\!\Big(\mathrm{sacc}_{ij} \cdot m^Q_i\, m^K_j \cdot 5793,\ \ n^Q_i + n^K_j + 15 - 16\Big)
$$

```python
score_scale = q.scale * k.scale.swapaxes(-2, -1) * INV_SQRT_HEAD_DIM
scores = score_scale.rescale(score_accumulator, FRAC_BITS)
```

The largest product is $20 + 7 + 7 + 13 = 47$ bits.

### 7.3. Integer softmax

**Step 1: subtract the max** (over tokens with mask = 1 only):
$[t_{ij}] = \max_{j'} [z_{ij'}] - [z_{ij}] \ge 0$.

**Step 2: turn $e^{-t}$ into $2^{-w}$.** Since $e^{-t} = 2^{-t \log_2 e}$, with
$\mathrm{LOG2E} = \operatorname{round}(2^{15} \log_2 e) = 47\,274$ (Q.15):

$$
[w] = \operatorname{round\_shift}\!\left([t] \cdot \mathrm{LOG2E},\ 15\right) \qquad \text{(Q.16)}
$$

**Step 3: split into integer and fractional parts:** $w_I = [w] \gg 16$,
$w_F = [w] \mathbin{\&} (2^{16} - 1)$. Then $2^{-w} = 2^{-w_F/2^{16}} \cdot 2^{-w_I}$.

**Step 4: look up the fractional part, shift by the integer part.** A 257-entry table in Q.15:
$\mathrm{EXP2}[k] = \operatorname{round}(2^{15} \cdot 2^{-k/256})$.

$$
\varepsilon_{ij} = \begin{cases}
\mathrm{EXP2}\big[\operatorname{round\_shift}(w_F, 8)\big] \gg w_I & w_I \le 15 \text{ and mask} = 1 \\
0 & \text{otherwise}
\end{cases}
$$

The largest element has $t = 0$, so $\varepsilon = 2^{15}$ (equal to 1.0).

**Step 5: sum and probability codes:**

$$
E_i = \sum_j \varepsilon_{ij}\ (\text{Q.15}), \qquad
P_{q,ij} = \operatorname{round\_shift}\!\left(127 \cdot \varepsilon_{ij},\ 15\right) \in [0, 127]\ (\text{INT8})
$$

Then $p_{ij} \approx P_{q,ij} / (127 E_i)$. The division by $E_i$ is not done per element but
folded into the context step.

### 7.4. Context

$$
\mathrm{cacc}_{id} = \sum_{j} P_{q,ij}\, V_{q,jd}, \qquad |\mathrm{cacc}| \le 128 \cdot 127^2 < 2^{21}
\quad \text{(22-bit register)}
$$

$1/(127 E_i)$ is computed **once per row** by `reciprocal_fixed` (section 13), which returns a
`Scale`. It is multiplied by the per-channel scale of $V$, then the result is converted to Q.16:

```python
inverse_total = reciprocal_fixed(PROBABILITY_MAX * total, self.reciprocal_lut)
context = (v.scale * inverse_total).rescale(context_accumulator, FRAC_BITS)
```

The largest product is $22 + 7 + 17 = 46$ bits. The 12 heads are concatenated into a
384-dimensional vector, 32-bit register, Q.16.

---

## 8. Residual addition

Code: [`layers/attention_output.py`](layers/attention_output.py), [`layers/feed_forward.py`](layers/feed_forward.py).

Both operands are Q.16, so $[h'] = [\mathrm{dense}(\cdot)] + [h]$ is an exact 33-bit addition
with no scale alignment. The result goes straight into LayerNorm.

---

## 9. LayerNorm

Code: [`layers/int_layer_norm.py`](layers/int_layer_norm.py).

$$
y_i = \gamma_i \cdot \frac{x_i - \mu}{\sqrt{\sigma^2 + \varepsilon}} + \beta_i
$$

### 9.1. Idea: remove the division by $N$

Let $d_i = N x_i - \sum_j x_j = N (x_i - \mu)$. Then $\lVert d \rVert = N \sqrt{\sum (x - \mu)^2}$
and $\sigma = \sqrt{\sum (x - \mu)^2 / N}$, so:

$$
\frac{x_i - \mu}{\sigma} = \sqrt{N} \cdot \frac{d_i}{\lVert d \rVert}
\qquad\Rightarrow\qquad
y_i = \underbrace{\left(\gamma_i \sqrt{N}\right)}_{G_i\ \text{(offline)}} \cdot \frac{d_i}{\lVert d \rVert} + \beta_i
$$

Two key points:

- $\sqrt{N}$ is a constant, folded into $G = \gamma\sqrt{384}$ (Q.10, 18 bits).
- $d / \lVert d \rVert$ **does not depend on the input scale**: multiplying the whole row by a
  constant leaves the ratio unchanged. So the whole row can be shifted by any number of bits.
  $\varepsilon = 10^{-12}$ is ignored.

### 9.2. Steps

Example from the LayerNorm after the embedding, 2nd token of the sentence "Xin chào" (first 4
elements only):

| Step | Operation | Width | Example |
|---|---|---|---|
| 1 | Input $x$ (Q.16) | 33–34 bits | `796, -2268, -66, -814` |
| 2 | $d = 384 x - \sum x$ | ~44 bits | `327657, -848919, -3351, -290583` |
| 3 | $s = \operatorname{leading\_one}(\max\lvert d\rvert) + 1 - 18$, $e = d \gg s$ | **18 bits** | $\max\lvert d\rvert = 1\,936\,023$ (21 bits) → $s = 4$; `e = 20478, -53058, -210, -18162` |
| 4 | $S = \sum e^2$ | **48 bits** | $718\,860\,868\,128$ (41 bits) |
| 5 | $1/\sqrt{S}$ = `Scale(m, n)` (section 13) | $m$ 17 bits | $40525 \cdot 2^{-35} = 1.17943 \times 10^{-6}$ |
| 6 | $\text{norm} = e \cdot m \gg (n - 17)$, saturated to $\pm(2^{17}-1)$ | **18 bits**, Q.17 | `3166, -8202, -32, -2808` = `0.02416, -0.06258, -0.00024, -0.02142` |
| 7 | $y = (\text{norm} \cdot G) \gg 11 + \beta$ | 32 bits, Q.16 | `0.37247, -1.15848, 0.02684, -0.39482` |

For comparison, the float LayerNorm gives `0.37245, -1.15851, 0.02680, -0.39478`; the difference
is a few LSBs of Q.16.

**Explanation of each step:**

- **Step 3 (scale down):** $d$ has up to 44 bits; squaring it directly would give 88 bits. The
  whole row is shifted so that its largest element fits in 18 signed bits (the 18-bit multiplier
  port of the DSP48E2). Dividing every element by the same $2^s$ also divides $\lVert d \rVert$
  by $2^s$, so $e / \lVert e \rVert = d / \lVert d \rVert$. Each row has its own $s$.
- **Step 4 (sum of squares):** each $e^2$ is an $18 \times 18$ multiplication; the sum of 384 of
  them fits the 48-bit accumulator of the DSP48E2.
- **Step 5 (1/√S):** write $S = m \cdot 2^{E}$ with $E$ even and $m \in [1, 4)$; then
  $1/\sqrt{S} = (1/\sqrt{m}) \cdot 2^{-E/2}$. $1/\sqrt{m}$ comes from a 768-entry table refined
  by one Newton step. Done **once per row**.
- **Step 6 (normalize):** $d/\lVert d \rVert \in [-1, 1]$, so in Q.17 it fits 18 bits. A value of
  exactly 1.0 happens only when the row has a single non-zero element, so it is clamped to
  $2^{17} - 1$.
- **Step 7 (gamma, beta):** norm has 17 fractional bits, $G$ has 10, the product 27; a shift by
  11 bits brings it to Q.16, then $\beta$ (Q.16) is added.
- **Constant row** ($d = 0$, $S = 0$): rsqrt is skipped and the result is $\beta$.

Each element needs only 3 multiplications ($e^2$, $e \cdot m$, $\text{norm} \cdot G$), each
fitting one DSP48E2. On the FPGA the whole row must be buffered ($384 \times 33$ bits) because the
row is scanned several times (sum, peak, sum of squares, normalization).

---

## 10. GELU

Code: [`utils/gelu.py`](utils/gelu.py).

$$
\operatorname{GELU}(x) = x \cdot \Phi(x), \qquad \Phi(x) = \tfrac{1}{2}\left(1 + \operatorname{erf}(x / \sqrt{2})\right)
$$

$\Phi$ is smooth and lies in $[0, 1]$, so a table of $\Phi$ followed by a multiplication by $x$
is enough. The table covers $[-8, 8)$ with a step of $2^{-6}$: 1024 entries, Q.15 (fits one
BRAM18).

$$
\mathrm{idx} = \operatorname{clip}\!\Big(\operatorname{round\_shift}([x],\ 16 - 6) + 512,\ 0,\ 1023\Big), \qquad
[\operatorname{GELU}(x)] = \operatorname{round\_shift}\!\left([x] \cdot \mathrm{PHI}[\mathrm{idx}],\ 15\right)
$$

GELU takes the Q.16 output of `dense1` directly (not rounded to INT8). Outside $[-8, 8)$,
$\Phi \approx 0$ or $1$, so saturating the address is enough. The result is stored in a 32-bit
Q.16 register.

---

## 11. Mean pooling

Code: [`layers/mean_pooling.py`](layers/mean_pooling.py).

$$
\bar{h}_d = \frac{1}{c} \sum_{i:\,M_i = 1} h_{id}, \qquad c = \sum_i M_i
$$

Integer accumulation over the tokens with mask = 1, then multiplication by the reciprocal of the
token count ($1/c$ is a `Scale` from `reciprocal_fixed`, section 13):

```python
inverse_count = reciprocal_fixed(counts, self.reciprocal_lut)
return inverse_count.rescale(summed, hidden_states.frac)
```

The output is the Q.16 sentence embedding (32-bit register), shape $(B, 384)$.

---

## 12. RAG score: cosine

Code: [`utils/similarity.py`](utils/similarity.py).

$$
\operatorname{score}(a, b) = \frac{a \cdot b}{\lVert a \rVert\, \lVert b \rVert}
$$

1. **Scale down** each vector to 16 signed bits with a shift based on its peak, as in step 3 of
   LayerNorm. The scale of a vector cancels in the cosine, so the result is unchanged.
2. **Dot product and norms:** $\mathrm{dot} = \sum \hat a \hat b$; $1/\lVert \hat a \rVert$ and
   $1/\lVert \hat b \rVert$ are two `Scale`s from `rsqrt_fixed`.
3. **Divide by $\lVert \hat a \rVert$ first** so that the intermediate result stays within 64
   bits, then divide by $\lVert \hat b \rVert$:

```python
partial = inverse_a.rescale(dot, frac=15)
score = inverse_b.rescale(partial, frac=15)       # Q.15, 17-bit register
```

In a RAG system, document vectors can be normalized ahead of time when the index is built; at
query time only the dot product and one rsqrt for the query remain.

---

## 13. rsqrt and reciprocal

Code: [`utils/rsqrt.py`](utils/rsqrt.py), [`utils/reciprocal.py`](utils/reciprocal.py).

Both use the same approach: **normalize → table lookup → one Newton step**, and return a `Scale`
$y \cdot 2^{-s}$ (17-bit mantissa $y$). If the input has a `frac`, it is included in $s$.

| | rsqrt: $1/\sqrt{v}$ | reciprocal: $1/v$ |
|---|---|---|
| Normalization | $v = m \cdot 2^{E}$, $E$ even, $m \in [1, 4)$ | $v = m \cdot 2^{p}$, $m \in [1, 2)$ |
| Table | 768 entries, $2^{16}/\sqrt{m}$ | 256 entries, $2^{16}/m$ |
| Newton | $y \leftarrow y (3 - m y^2) / 2$ | $y \leftarrow y (2 - m y)$ |
| Result | $y \cdot 2^{-(16 + E/2)}$ | $y \cdot 2^{-(16 + p)}$ |
| Used in | LayerNorm, cosine | softmax ($1/(127E)$), mean pooling ($1/c$) |
| Relative error | $< 10^{-4}$ | $< 10^{-4}$ |

$m$ is obtained with `leading_one` (priority encoder) and a shift. The leading bits of $m$ are the
table address. Every operation in the Newton step is a multiplication or a shift.

Example $v = 1000$ (rsqrt): $E = 8$, $m = 3.906$, the table gives $y_0 = 33\,151$, Newton gives
$y_1 = 33\,159$; $33\,159 \cdot 2^{-20} = 0.0316229$ (exact: $0.0316228$).

---

## 14. Registers and LUTs

### 14.1. Declared registers (`resize`)

| Register | Width | Declared in |
|---|---|---|
| Embedding lookup output | 32 bits, Q.16 | `bert_embedding.py` |
| `Linear` accumulator | 32 bits | `linear.py` |
| `Linear` output | 32 bits, Q.16 | `linear.py` |
| INT8 codes after quantization | 8 bits | `int_quantize.py` |
| Attention score accumulator | 20 bits | `self_attention.py` |
| Softmax probability codes | 8 bits | `softmax.py` |
| Context accumulator | 22 bits | `self_attention.py` |
| Context output | 32 bits, Q.16 | `self_attention.py` |
| LayerNorm: $e$ after scaling down | 18 bits | `int_layer_norm.py` |
| LayerNorm: $\sum e^2$ | 48 bits | `int_layer_norm.py` |
| LayerNorm: output | 32 bits, Q.16 | `int_layer_norm.py` |
| GELU: output | 32 bits, Q.16 | `feed_forward.py` |
| rsqrt / reciprocal mantissa | 17 bits unsigned | `rsqrt.py`, `reciprocal.py` |
| Pooling: output | 32 bits, Q.16 | `mean_pooling.py` |
| Cosine: scaled-down vector / score | 16 bits / 17 bits (Q.15) | `similarity.py` |

The width of the other intermediate signals (products before shifting, sums…) is computed by the
rules of section 1.2.

### 14.2. Constants and LUTs

| Name | Value / size | Format |
|---|---|---|
| $R = \lceil 2^{24}/127 \rceil$ | 132 105 | division by 127 when choosing the scale |
| $1/\sqrt{32}$ | `Scale.const(5793, 15)` | attention scores |
| $\mathrm{LOG2E}$ | 47 274 | Q.15 |
| ROM $1/m$ (quantization) | 128 entries | 23 bits unsigned, $2^{22}/m$ |
| EXP2 (softmax) | 257 entries | 16 bits unsigned, Q.15 |
| PHI (GELU) | 1024 entries | 16 bits unsigned, Q.15 |
| RSQRT | 768 entries | 17 bits unsigned, Q.16 (values 32 776..65 472) |
| RECIP (reciprocal) | 256 entries | 17 bits unsigned, Q.16 (values 32 800..65 408) |

### 14.3. Notes for the move to RTL

- **The widest products** are $x \cdot \mathrm{RECIP}[m]$ in quantization (about 55 bits) and
  $P \cdot R$ when choosing the scale (about 57 bits, but only once per token). A DSP48E2
  multiplies only $27 \times 18$ bits; these operations should be narrowed (for example by
  shifting $x$ down before the multiplication), and the NumPy model changed first so that it stays
  bit-exact with the RTL.
- **Array shifts:** when the shift amount differs per element, the result width is inferred from
  the range of shift amounts in the data of the run, not from the declared width of the shift
  amount. The registers of section 14.1 are always checked strictly.
- **Memory:** the word embedding table ($250\,037 \times 384$ INT8 ≈ 96 MB) and the weights of
  the 12 layers (≈ 21 MB INT8) do not fit the on-chip memory of the KV260 and must be read from
  DDR.

---

## 15. Accuracy

Measured with `python model/main.py` with the 20 default passages and the query "Hợp đồng bị vô
hiệu khi nào?" ("When is a contract void?"), against PyTorch float32. The percentage error is
$100 \cdot |\hat y - y| / (\max y - \min y)$.

| Quantity | INT8 with one scale per tensor (old design) | Current |
|---|---|---|
| Sentence-embedding cosine | 0.847 – 0.914 | 0.9985 – 0.9997 |
| Mean / max embedding error | 7.1% / 25.6% | 0.33–0.78% / 1.3–3.7% |
| Max RAG score error | 0.087 | 0.012 |

The top 3 results are identical to PyTorch. Two pairs of passages swap places; in both pairs the
PyTorch scores are close (differences of 0.008 and 0.0009).

The error grows across layers and is largest in the FFN of the last layers; LayerNorm pulls the
error back down after each block. See the detailed tables in `model/report.md` after a run.

---

## 16. Running and testing

Needs the file `pretrained/paraphrase-multilingual-MiniLM-L12-v2/onnx/model.onnx` (path set in `config.py`). Create the environment with `uv`:

```bash
uv venv model/.venv --python 3.12
```
```bash
uv pip install --python model/.venv -r model/requirements.txt
```

**Compare with PyTorch and write the report:**

```bash
python model/main.py
```

The command asks for the query and the passages (press Enter for the defaults), then writes
`model/report.md` with: the passage ranking of PyTorch and NumPy; RAG scores, errors and ranks;
the sentence-embedding error of each sentence; the error of each layer and of each step inside
each encoder layer.

**Run only the NumPy model and print a trace:**

```bash
python model/golden/main.py
```

**Tests:**

```bash
python -m unittest model.test_numpy_model -v
```

These include tests for `Fixed` and `Scale` (width rules, overflow, bit shifts, LUTs,
configurable scales), tests for each integer block against float (no weights needed), and an
end-to-end test against PyTorch (run only when `model.onnx` is present).
