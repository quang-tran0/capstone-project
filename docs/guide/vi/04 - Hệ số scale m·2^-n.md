---
tags: [minilm, fpga, hwtypes, scale]
---

# Chương 4 — Hệ số scale $m \cdot 2^{-n}$

← [[03 - Kiểu dữ liệu phần cứng Fixed]] | Tiếp: [[05 - Lưu trữ số]] →

Code: `model/golden/hwtypes/scale.py`

## 4.1. Scale là gì

Khi một tensor được lưu dưới dạng các mã INT8, một **hệ số tỉ lệ** (scale) $S$ cho biết mỗi mã đại diện cho giá trị thực nào:

$$
x \approx x_q \cdot S, \qquad x_q \in [-127, 127]
$$

Ví dụ: một hàng có giá trị lớn nhất là 2.34 sẽ có $S \approx 2.34 / 127 = 0.0184$. Mã 127 đại diện cho 2.34, mã 20 đại diện cho 0.37.

## 4.2. Vì sao dùng dạng $m \cdot 2^{-n}$

Scale là một số thực, mà FPGA thì không muốn làm việc với số thực. Dự án viết mọi scale dưới dạng:

$$
S = m \cdot 2^{-n}, \qquad m, n \text{ là số nguyên không dấu}
$$

Khi đó, nhân với $S$ chỉ cần **một bộ nhân** (nhân với $m$) và **một bộ dịch** (dịch phải $n$ bit). Không cần dấu phẩy động, không cần phép chia.

Ví dụ: $S = 0.018555 \approx 76 \cdot 2^{-12}$ ($76 / 4096 = 0.018555$).

## 4.3. Định dạng mặc định: 7 + 5 bit

$$
m \in [1, 127]\ (7 \text{ bit}), \qquad n \in [0, 31]\ (5 \text{ bit})
$$

- **$m$ được chọn lớn nhất có thể** (với trọng số MiniLM, $m$ luôn nằm trong $[64, 127]$), nên luôn mang 7 bit có nghĩa.
- **$n$ cần 5 bit** vì scale của trọng số thường ở mức $10^{-3}$–$10^{-4}$, nhỏ hơn $2^{-15}$. Trên MiniLM, $n$ của trọng số nằm trong 11..18 và của bảng word embedding nằm trong 14..22. Nếu chỉ có 4 bit ($n \le 15$), các scale nhỏ sẽ có $m$ chỉ vài đơn vị và mất độ chính xác.
- Tổng cộng một scale chiếm **12 bit**.

## 4.4. `ScaleFormat`: độ rộng cấu hình được

```python
ScaleFormat(m_bits=7, n_bits=5)
```

Có thể thay đổi độ rộng của cả hai trường để thử các phương án phần cứng khác nhau:

| Thuộc tính / phương thức | Ý nghĩa |
|---|---|
| `m_max`, `n_max` | $2^{m\_bits} - 1$ và $2^{n\_bits} - 1$ (mặc định là 127 và 31) |
| `scale(m, n)` | Tạo một `Scale`, kiểm tra cả hai trường có vừa định dạng không |
| `from_float(s)` | Offline: chọn $(m, n)$ cho số thực $s$ |
| `from_peak(peak, code_max)` | Lúc chạy, chỉ dùng số nguyên: chọn $(m, n) \approx \text{peak} / \text{code\_max}$ |

```python
fmt = ScaleFormat(m_bits=4, n_bits=3)    # m <= 15, n <= 7
q = quantize(x, scale_format=ScaleFormat(5, 4), code_bits=6)
```

Cách chọn $(m, n)$ được giải thích trong [[06 - Lượng tử hóa]].

## 4.5. `Scale`: các phép toán

`Scale(m, n)` chứa hai trường `Fixed` không dấu. Chúng có shape, nên một `Scale` có thể chứa nhiều scale (mỗi token một scale, mỗi cột một scale) và tự broadcast trong lúc tính.

| Phép toán | Ý nghĩa |
| --- | --- |
| `S1 * S2` | $m = m_1 m_2$, $n = n_1 + n_2$; đầy đủ độ rộng, không làm tròn |
| `S.rescale(value, frac)` | Gắn scale $S$ vào số nguyên `value`: trả về $\text{value} \cdot m \cdot 2^{-n}$ ở Q.`frac` (xem bên dưới) |
| `S[idx]`, `S.swapaxes(...)` | Chọn hàng, hoán đổi trục như với mảng |
| `S.pack()` | Ghép $\{m, n\}$ thành một word (mặc định 12 bit) |
| `Scale.const(m, n)` | Một hằng số, ví dụ $1/\sqrt{32} \approx$ `Scale.const(5793, 15)` |

### Nhân hai scale

$$
(m_1 2^{-n_1}) \cdot (m_2 2^{-n_2}) = (m_1 m_2) \cdot 2^{-(n_1 + n_2)}
$$

Trong phần cứng: một bộ nhân 7 × 7 bit (kết quả 14 bit) và một bộ cộng 5 bit.

### Rescale - nhân với scale và đổi định dạng

#### `value` là gì

`rescale` luôn liên quan đến **hai thứ khác nhau**:

| Thứ | Là gì | Ví dụ |
| --- | --- | --- |
| `value` | **Dữ liệu**: một số nguyên (hoặc mảng số nguyên) chưa có ý nghĩa thực | Bộ tích lũy sau phép nhân ma trận, các mã INT8 của bảng embedding |
| `self` (scale $S$) | **Hệ số** cho biết một đơn vị của `value` có giá trị bao nhiêu | $S = m \cdot 2^{-n}$ |

$m$ và $n$ thuộc về **scale**, không thuộc về `value`. Giá trị thực mà `value` biểu diễn là:

$$
\text{giá trị thực} = \text{value} \times S = \text{value} \times m \times 2^{-n}
$$

Hãy nghĩ đến một hóa đơn: `value` là **số lượng** (chẳng hạn 26 375 món hàng) và $S$ là **đơn giá**. Thành tiền là tích của hai số đó. `rescale` tính đúng tích ấy và trả về ở Q.16, để các bước sau dùng chung một đơn vị.

Ví dụ trong `Linear` ([[07 - Lớp Linear]]):

- Systolic array cho ra $\text{acc} = -26375$, một tổng các tích INT8 × INT8 chưa có đơn vị rõ ràng.
- Scale tương ứng là $S = S_x \cdot S_w = 6080 \cdot 2^{-28}$ (scale đầu vào nhân scale trọng số).
- Giá trị thực là $-26375 \times 6080 \times 2^{-28} = -0.5974$.

Ở đây `value = acc`, còn `m = 6080` và `n = 28` thuộc về scale.

#### Rescale phải làm gì

Đầu vào: số nguyên `value` và scale $(m, n)$.
Đầu ra: **một số nguyên mới ở Q.16** biểu diễn cùng giá trị thực, tức là số nguyên $y$ thỏa

$$
y \cdot 2^{-16} \approx \text{value} \cdot m \cdot 2^{-n}
\qquad\Longleftrightarrow\qquad
y \approx \text{value} \cdot m \cdot 2^{16 - n}
$$

Vế phải chỉ có hai phép toán:

1. **Nhân `value` với $m$:** phép nhân số nguyên, chính xác tuyệt đối.
2. **Nhân với $2^{16 - n}$:** tức là **dịch phải $n - 16$ bit** (có làm tròn). Nếu $n < 16$ thì đó là dịch trái.

$$
y = \operatorname{round\_shift}\big(\text{value} \cdot m,\ n - 16\big)
$$

#### Vì sao chỉ cần dịch theo $n$

Vì $m$ đã được **nhân vào `value`** ở bước 1, nên sau đó không còn gì của $m$ cần xử lý nữa. Hãy theo dõi "một đơn vị của số nguyên có giá trị bao nhiêu" qua các bước, với ví dụ ở trên:

| Bước | Số nguyên đang giữ | Một đơn vị có giá trị | Giá trị thực |
|---|---|---|---|
| Bắt đầu | `value` = −26 375 | $S = 6080 \cdot 2^{-28}$ | $-26375 \times 6080 \times 2^{-28} = -0.5974$ |
| Sau bước 1: × $m$ | `value · m` = −160 360 000 | $2^{-28}$ | $-160\,360\,000 \times 2^{-28} = -0.5974$ |
| Sau bước 2: dịch phải $28 - 16 = 12$ | $y$ = −39 150 | $2^{-16}$ (Q.16) | $-39150 \times 2^{-16} = -0.5974$ |

Cột cuối không bao giờ đổi: mỗi bước chỉ đổi cách biểu diễn, không đổi giá trị. Bước 1 chuyển $m$ từ "đơn giá" sang "số lượng", nên đơn giá chỉ còn là một lũy thừa của 2. Chuyển đổi giữa các lũy thừa của 2 chỉ cần một phép dịch.

Bước 1 là chính xác (số nguyên nhân số nguyên). Sai số duy nhất nằm ở bước 2, tối đa ½ LSB của Q.16 nhờ làm tròn.

#### Tham số `frac` và `value.frac`

Code tổng quát hơn công thức trên một chút:

```python
def rescale(self, value, frac):
    return (value * self.m).round_shift(self.n + (value.frac - frac), frac=frac)
```

| Tham số | Ý nghĩa |
|---|---|
| `frac` | Định dạng đầu ra mong muốn Q.`frac`. Thường là 16; cosine dùng 15; LayerNorm dùng 17 |
| `value.frac` | Nếu `value` bản thân là số dấu phẩy tĩnh (không phải số nguyên thuần), số bit phần phân của nó được tính vào lượng dịch |

Lượng dịch tổng quát là $n + \text{value.frac} - \text{frac}$. Với bộ tích lũy hoặc các mã INT8, `value.frac = 0` và `frac = 16`, nên lượng dịch là $n - 16$ như trên.

#### Ví dụ bằng code

```python
acc = Fixed.const(-26375)                            # value: một số nguyên, frac = 0
scale = Scale.const(76, 12) * Scale.const(80, 16)   # S_x * S_w: m = 6080, n = 28
y = scale.rescale(acc, frac=16)
# bước 1: -26375 * 6080      = -160 360 000
# bước 2: round_shift(..., 28 + 0 - 16 = 12) = -39150     (Q.16)
y.to_float()                                         # -0.5974
```

#### Rescale được dùng ở đâu

| Nơi dùng | `value` | Scale $(m, n)$ |
|---|---|---|
| `Linear` ([[07 - Lớp Linear]]) | Bộ tích lũy INT8 × INT8 | $S_x \cdot S_w$: scale của token × scale của cột trọng số |
| Embedding ([[08 - Lớp Embedding]]) | Các mã INT8 của một hàng trong bảng | Scale của hàng đó |
| Điểm attention ([[09 - Self-attention và softmax]]) | Bộ tích lũy $QK^\top$ | $S_Q \cdot S_K \cdot (1/\sqrt{32})$ |
| Context ([[09 - Self-attention và softmax]]) | Bộ tích lũy $PV$ | $S_V \cdot \frac{1}{127E}$ |
| Mean pooling ([[12 - Mean pooling và cosine]]) | Tổng theo token (Q.16) | $1/c$ |
| LayerNorm ([[10 - Lớp LayerNorm]]) | Độ lệch đã thu nhỏ $e$ | $1/\sqrt{S}$ |

Mọi trường hợp đều theo một khuôn: **có một số nguyên cần gắn đơn vị, và một scale cho biết đơn vị đó là gì**.

## 4.6. `QTensor`

`QTensor(codes, scale)` ghép **các mã nguyên** (thường là INT8) với **scale** của chúng. Đây là dạng dữ liệu đi vào mọi phép nhân ma trận. `dequantize()` trả về giá trị thực, chỉ dùng để debug.

---

← [[03 - Kiểu dữ liệu phần cứng Fixed]] | Tiếp: [[05 - Lưu trữ số]] →
