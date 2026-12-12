---
tags: [minilm, fpga, attention, softmax]
---

# Chương 9 — Self-attention và softmax

← [[08 - Lớp Embedding]] | Tiếp: [[10 - Lớp LayerNorm]] →

Code: `model/golden/layers/self_attention.py`, `model/golden/utils/softmax.py`

## 9.1. Công thức gốc

$$
\operatorname{Attention}(Q, K, V) = \operatorname{softmax}\!\left(\frac{Q K^\top}{\sqrt{D}} + M\right) V
$$

$M$ là mask: bằng $-\infty$ tại các token padding để chúng không nhận attention. MiniLM có 12 head, mỗi head thực hiện phép tính này trên 32 chiều.

Có ba phần khó khi dùng số nguyên: nhân với $1/\sqrt{32}$, hàm `exp` trong softmax, và phép chia cho tổng trong softmax. Chương này lần lượt xử lý từng phần.

## 9.2. Q, K, V

Đầu vào $[h]$ (Q.16) được lượng tử hóa **một lần** cho mỗi token và dùng chung cho ba lớp `Linear` ([[07 - Lớp Linear]]). Các kết quả $[Q], [K], [V]$ ở Q.16 được tách thành 12 head và **lượng tử hóa lại**:

- $Q$, $K$: mỗi token một scale (trong từng head).
- $V$: mỗi kênh một scale (trong từng head), vì bước context lấy tổng theo token (xem [[06 - Lượng tử hóa#6.4. Scale bao phủ trục nào]]).

## 9.3. Điểm attention: gộp $1/\sqrt{D}$ vào scale

$$
\mathrm{sacc}_{ij} = \sum_{d=1}^{32} Q_{q,id}\, K_{q,jd}, \qquad |\mathrm{sacc}| \le 32 \cdot 127^2 < 2^{19}
$$

Một thanh ghi có dấu 20 bit là đủ. Điểm thực là

$$
z_{ij} = \mathrm{sacc}_{ij} \cdot S^Q_i \cdot S^K_j \cdot \frac{1}{\sqrt{32}}
$$

Hằng số $1/\sqrt{32}$ cũng được viết dưới dạng $m \cdot 2^{-n}$: `Scale.const(5793, 15)`, vì $5793 / 2^{15} = 0.17679 \approx 1/\sqrt{32}$. Như vậy cả ba thừa số chỉ là tích của ba scale:

```python
score_scale = q.scale * k.scale.swapaxes(-2, -1) * INV_SQRT_HEAD_DIM
scores = score_scale.rescale(score_accumulator, 16)        # Q.16
```

$$
[z_{ij}] = \operatorname{round\_shift}\!\Big(\mathrm{sacc}_{ij} \cdot m^Q_i\, m^K_j \cdot 5793,\ \ n^Q_i + n^K_j + 15 - 16\Big)
$$

Tích rộng nhất là $20 + 7 + 7 + 13 = 47$ bit.

## 9.4. Softmax số nguyên

$$
p_{ij} = \frac{e^{z_{ij}}}{\sum_{j'} e^{z_{ij'}}} = \frac{e^{z_{ij} - z_{\max}}}{\sum_{j'} e^{z_{ij'} - z_{\max}}}
$$

### Bước 1 — Trừ đi giá trị lớn nhất

$$
[t_{ij}] = \max_{j'} [z_{ij'}] - [z_{ij}] \ge 0 \qquad \text{(chỉ các token có mask = 1)}
$$

Sau bước này mọi số mũ đều $\le 0$, nên $e^{-t} \in (0, 1]$ và không bao giờ tràn.

### Bước 2 — Đổi từ cơ số $e$ sang cơ số 2

Vì $e^{-t} = 2^{-t \log_2 e}$, ta nhân với hằng số $\mathrm{LOG2E} = \operatorname{round}(2^{15} \log_2 e) = 47\,274$ (Q.15):

$$
[w] = \operatorname{round\_shift}\!\left([t] \cdot \mathrm{LOG2E},\ 15\right) \qquad \text{(Q.16)}
$$

Vì sao dùng cơ số 2: lũy thừa của 2 với số mũ nguyên chỉ là một phép dịch.

### Bước 3 — Tách phần nguyên và phần phân

$$
w_I = [w] \gg 16, \qquad w_F = [w] \mathbin{\&} (2^{16} - 1), \qquad
2^{-w} = 2^{-w_F / 2^{16}} \cdot 2^{-w_I}
$$

- $2^{-w_I}$: dịch phải $w_I$ bit.
- $2^{-w_F/2^{16}}$ với phần phân trong $[0, 1)$: tra bảng.

### Bước 4 — Tra bảng và dịch

Một bảng 257 phần tử ở Q.15, phủ $[0, 1]$ với bước $1/256$:

$$
\mathrm{EXP2}[k] = \operatorname{round}\!\left(2^{15} \cdot 2^{-k/256}\right), \quad k = 0..256
$$

$$
\varepsilon_{ij} = \begin{cases}
\mathrm{EXP2}\big[\operatorname{round\_shift}(w_F, 8)\big] \gg w_I & w_I \le 15 \text{ và mask} = 1 \\
0 & \text{trường hợp khác}
\end{cases}
$$

Phần tử lớn nhất có $t = 0$, nên $\varepsilon = 2^{15}$ (tức 1.0). Nếu $w_I > 15$ thì $e^{-t} < 2^{-15}$, quá nhỏ, được xem là 0.

### Bước 5 — Tổng và các mã xác suất

$$
E_i = \sum_j \varepsilon_{ij} \ \ (\text{Q.15}), \qquad
P_{q,ij} = \operatorname{round\_shift}\!\left(127 \cdot \varepsilon_{ij},\ 15\right) \in [0, 127]
$$

$P_q$ là một mã INT8: phần tử lớn nhất ánh xạ thành 127. Khi đó

$$
p_{ij} = \frac{\varepsilon_{ij}}{E_i} \approx \frac{P_{q,ij}}{127 \cdot E_i}
$$

**Phép chia cho $E_i$ không thực hiện theo từng phần tử**; nó được gộp vào bước context bên dưới. Cả hàng chỉ cần một giá trị nghịch đảo.

## 9.5. Context

$$
\mathrm{cacc}_{id} = \sum_{j} P_{q,ij}\, V_{q,jd}, \qquad |\mathrm{cacc}| \le 128 \cdot 127^2 < 2^{21}
$$

Một thanh ghi có dấu 22 bit. Giá trị thực:

$$
\mathrm{ctx}_{id} = \sum_j p_{ij} v_{jd} \approx \mathrm{cacc}_{id} \cdot S^V_d \cdot \frac{1}{127 \cdot E_i}
$$

$1/(127 E_i)$ được tính **một lần cho mỗi hàng** bởi `reciprocal_fixed` ([[13 - rsqrt và nghịch đảo]]), hàm này trả về một `Scale`. Nhân nó với scale của $V$ rồi rescale:

```python
inverse_total = reciprocal_fixed(127 * total, self.reciprocal_lut)
context = (v.scale * inverse_total).rescale(context_accumulator, 16)
```

Tích rộng nhất là $22 + 7 + 17 = 46$ bit. 12 head được ghép lại thành một vector 384 chiều và lưu trong thanh ghi Q.16 32 bit.

## 9.6. Tổng hợp thanh ghi

| Tín hiệu | Độ rộng |
|---|---|
| $Q_q$, $K_q$, $V_q$ | 8 bit |
| $\mathrm{sacc}$ | 20 bit |
| $[z]$ (điểm) | Q.16 |
| $\varepsilon$ | Q.15, 16 bit |
| $E$ (tổng) | $\le 2^{22}$ với 128 token |
| $P_q$ | 8 bit, $[0, 127]$ |
| $\mathrm{cacc}$ | 22 bit |
| context | 32 bit, Q.16 |

---

← [[08 - Lớp Embedding]] | Tiếp: [[10 - Lớp LayerNorm]] →
