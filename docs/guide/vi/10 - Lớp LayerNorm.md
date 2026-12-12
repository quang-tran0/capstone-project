---
tags: [minilm, fpga, layernorm]
---

# Chương 10 — LayerNorm

← [[09 - Self-attention và softmax]] | Tiếp: [[11 - GELU và residual]] →

Code: `model/golden/layers/int_layer_norm.py`

LayerNorm xuất hiện 25 lần trong MiniLM (1 lần sau embedding, 2 lần trong mỗi lớp encoder). Công thức gốc cần một phép chia và một phép căn bậc hai, cả hai đều không có trên đường dữ liệu số nguyên. Chương này trình bày cách loại bỏ cả hai.

## 10.1. Công thức gốc

Với một hàng gồm $N = 384$ phần tử:

$$
y_i = \gamma_i \cdot \frac{x_i - \mu}{\sqrt{\sigma^2 + \varepsilon}} + \beta_i,
\qquad
\mu = \frac{1}{N}\sum_{j} x_j,
\qquad
\sigma^2 = \frac{1}{N}\sum_{j} (x_j - \mu)^2
$$

## 10.2. Ý tưởng chính: loại bỏ phép chia cho $N$

Đặt

$$
d_i = N x_i - \sum_j x_j = N (x_i - \mu)
$$

$d$ được tính chính xác bằng số nguyên (không cần phép chia). Khi đó:

- $\lVert d \rVert = N \sqrt{\sum (x - \mu)^2}$
- $\sigma = \sqrt{\sum (x - \mu)^2 / N}$

Thay vào, các thừa số $N$ triệt tiêu và chỉ còn lại $\sqrt{N}$:

$$
\frac{x_i - \mu}{\sigma} = \sqrt{N} \cdot \frac{d_i}{\lVert d \rVert}
\qquad\Rightarrow\qquad
y_i = \underbrace{\left(\gamma_i \sqrt{N}\right)}_{G_i} \cdot \frac{d_i}{\lVert d \rVert} + \beta_i
$$

Có hai điều giúp phần cứng trở nên đơn giản:

1. **$\sqrt{N}$ là hằng số**, được gộp vào $\gamma$ từ offline: $G = \gamma \cdot \sqrt{384}$, lưu ở Q.10, 18 bit.
2. **$d / \lVert d \rVert$ không phụ thuộc vào scale đầu vào**: nhân cả hàng với một hằng số thì tỉ số không đổi. Vì vậy có thể dịch cả hàng đi bao nhiêu bit cũng được mà không gây sai số.

$\varepsilon = 10^{-12}$ được bỏ qua vì không đáng kể so với phương sai thực tế.

Phần còn lại (các bước 3–7 bên dưới) chỉ làm một việc: **tính $d / \lVert d \rVert$ bằng số nguyên**, rồi nhân với $G$ và cộng $\beta$.

## 10.3. Các bước, với dữ liệu thật

Ví dụ: LayerNorm sau embedding, token thứ 2 của câu "Xin chào". Chỉ hiển thị 4 trong 384 phần tử đầu.

### Bước 1–2: tính $d$

```
x[:4] = 796, -2268, -66, -814          (Q.16 → 0.01215, -0.03461, -0.00101, -0.01242)
d = 384·x − Σx
d[:4] = 327657, -848919, -3351, -290583
```

$384 \cdot x$ có thể thực hiện bằng phép dịch và phép cộng: $384 = 256 + 128$, nên $384x = (x \ll 8) + (x \ll 7)$.

### Bước 3: thu nhỏ $d$ để vừa 18 bit

**Vấn đề:** $d$ cần tới 44 bit (giá trị khoảng 1.9 triệu). Bước tiếp theo bình phương $d$. Phép nhân trực tiếp 44 × 44 bit cho 88 bit, không DSP nào chứa nổi. DSP48E2 chỉ nhân được $27 \times 18$ bit.

**Giải pháp:** dịch phải **cả hàng** cùng $s$ bit để phần tử lớn nhất vừa khít 18 bit có dấu:

```
max|d|            = 1 936 023
leading_one(...)  = 21            (giá trị này cần 21 bit)
s = 21 + 1 − 18   = 4             (+1 cho bit dấu; để giữ 18 bit, bỏ 4 bit thấp)
e = d >> 4
e[:4] = 20478, -53058, -210, -18162        max|e| = 121002 < 2¹⁷ ✓
```

**Vì sao kết quả vẫn đúng:** dịch phải 4 bit chia mỗi phần tử cho 16, nên $\lVert d \rVert$ cũng bị chia cho 16:

$$
\frac{e}{\lVert e \rVert} = \frac{d/16}{\lVert d \rVert / 16} = \frac{d}{\lVert d \rVert}
$$

Chỉ mất 4 bit thấp của mỗi phần tử. Phần tử lớn nhất vẫn giữ đủ 18 bit, nên mất mát rất nhỏ (độ chính xác tương đối khoảng $2^{-17}$). Mỗi hàng có $s$ riêng.

### Bước 4: tổng bình phương

```
S = Σ e²  (384 giá trị)  = 718 860 868 128          (cần 41 bit)
```

Mỗi $e^2$ là một phép nhân $18 \times 18$ bit (tối đa 36 bit). Cộng 384 giá trị như vậy thêm khoảng 9 bit, tối đa 45 bit, vừa với **bộ tích lũy 48 bit** của DSP48E2. Khi đó $\lVert e \rVert = \sqrt{S}$.

### Bước 5 - căn bậc hai nghịch đảo của S

Không dùng phép căn bậc hai, cũng không dùng phép chia.

Mục tiêu: $1/\sqrt{718\,860\,868\,128} \approx 1.17944 \times 10^{-6}$. Ba kỹ thuật (chi tiết trong [[13 - rsqrt và nghịch đảo]]):

**(a) Tách $S$ thành phần định trị × lũy thừa của 2**, giống dấu phẩy động:

```
S có 40 bit  →  số mũ E = 38   (chọn số chẵn)
S = m · 2³⁸    với m = 2.615       (luôn nằm trong [1, 4))
1/√S = 1/√m · 2⁻¹⁹
```

Số mũ phải chẵn để $38/2 = 19$ là số nguyên; khi đó phần lũy thừa của 2 chỉ là một phép dịch. Phần khó thu lại còn $1/\sqrt{m}$ với $m$ trong khoảng nhỏ $[1, 4)$.

**(b) Tra bảng** $1/\sqrt{m}$: 768 phần tử chia $[1, 4)$ thành các bước $1/256$. Cho $y \approx 0.6184$.

**(c) Một bước Newton** để tinh chỉnh: $y \leftarrow y \cdot (3 - m y^2) / 2$. Sai số tương đối giảm từ khoảng $10^{-3}$ xuống dưới $10^{-4}$.

**Kết quả** là một `Scale(m, n)`:

```
1/√S ≈ 40525 · 2⁻³⁵ = 1.1794327e-6        (chính xác: 1.1794447e-6)
```

($0.6184 \approx 40525 \cdot 2^{-16}$, cộng với phần số mũ $2^{-19}$, tổng cộng là $2^{-35}$.)

Bước này chạy **một lần cho mỗi hàng**, nên trong phần cứng có thể làm tuần tự mà không ảnh hưởng đến thông lượng.

### Bước 6: tính $d / \lVert d \rVert = e \cdot (1/\sqrt{S})$

Mỗi phần tử được nhân với $m = 40525$ rồi dịch để kết quả ở **Q.17**:

```
norm = (e · 40525) >> (35 − 17) = (e · 40525) >> 18

e[0] = 20478  →  20478·40525 >> 18 = 3166   →  3166 / 2¹⁷ = 0.024155

norm[:4]            = 3166, -8202, -32, -2808  →  0.024155, -0.062576, -0.000244, -0.021423
d/‖d‖ chính xác [:4]                            →  0.024153, -0.062578, -0.000247, -0.021420
```

Lượng dịch là $35 - 17 = 18$ bit vì giá trị thực là $e \cdot 40525 \cdot 2^{-35}$, và khi lưu ở Q.17 (thêm một thừa số $2^{17}$) thì còn lại phép dịch phải 18 bit.

**Vì sao là Q.17:** $d / \lVert d \rVert$ luôn nằm trong $[-1, 1]$ (không phần tử nào lớn hơn độ dài của cả vector). Q.17 cộng bit dấu vừa đúng 18 bit, khớp với cổng DSP 18 bit ở bước 7.

**Bão hòa tại $\pm(2^{17} - 1)$:** giá trị đúng bằng 1.0 chỉ xảy ra khi hàng có duy nhất một phần tử khác 0. $2^{17}$ không vừa 18 bit có dấu, nên được kẹp về $2^{17} - 1$.

### Bước 7: nhân với $G$, cộng $\beta$

$G = \gamma \sqrt{384}$ được tính trước ở Q.10:

```
γ[:4] = 0.8518, 0.8578, 0.7717, 0.7678
G = round(γ · √384 · 2¹⁰) = 17092, 17213, 15485, 15406
```

$$
y = (\text{norm} \cdot G) \gg 11 + \beta
$$

Lượng dịch là 11 bit vì norm có 17 bit phần phân và $G$ có 10, tổng là 27; Q.16 cần bỏ $27 - 16 = 11$ bit. $\beta$ đã ở Q.16 và được cộng trực tiếp.

```
y[0] = (3166 · 17092) >> 11 + (−2012) = 26422 − 2012 = 24410  →  0.372467

y (NumPy) [:4]  = 0.372467, -1.158478, 0.026840, -0.394821
LayerNorm float = 0.372452, -1.158512, 0.026797, -0.394778
```

Chênh lệch khoảng $10^{-5}$ đến $4 \times 10^{-5}$, vài LSB của Q.16.

### Trường hợp đặc biệt

Hàng hằng ($d = 0$, $S = 0$): bỏ qua rsqrt và kết quả là $\beta$.

## 10.4. Tóm tắt

| Bước | Việc làm | Độ rộng | Lý do |
|---|---|---|---|
| 1–2 | $d = 384x - \sum x$ | ~44 bit | Trừ trung bình chính xác, không cần phép chia |
| 3 | $e = d \gg s$ | 18 bit | Vừa cổng nhân 18 bit; $d/\lVert d\rVert$ không đổi |
| 4 | $S = \sum e^2$ | 48 bit | $\lVert e \rVert^2$ trong bộ tích lũy DSP |
| 5 | $1/\sqrt{S}$ = bảng + Newton + dịch theo số mũ | phần định trị 17 bit | Không sqrt, không phép chia; mỗi hàng một lần |
| 6 | $\text{norm} = e \cdot m \gg (n - 17)$ | 18 bit, Q.17 | Cho $d/\lVert d \rVert \in [-1, 1]$ |
| 7 | $y = \text{norm} \cdot G \gg 11 + \beta$ | 32 bit, Q.16 | $\sqrt{N}$ đã được gộp vào $G$ |

## 10.5. Trên FPGA

- **Chỉ 3 phép nhân cho mỗi phần tử**: $e^2$ ($18 \times 18$), $e \cdot m$ ($18 \times 17$), $\text{norm} \cdot G$ ($18 \times 18$). Mỗi phép vừa một DSP48E2.
- **Phải đệm cả hàng** ($384 \times 33$ bit $\approx$ 1.6 KB) trong BRAM, vì hàng được duyệt nhiều lần: tính $\sum x$; tính $d$ và $\max |d|$; tính $\sum e^2$; cuối cùng chuẩn hóa từng phần tử.
- rsqrt chạy một lần cho mỗi hàng, nên có thể làm tuần tự và nhỏ gọn.

## 10.6. Độ chính xác

- Thử với $\gamma$, $\beta$ ngẫu nhiên và đầu vào có các kênh ngoại lai lớn gấp 30 lần: sai số lớn nhất so với LayerNorm float dưới $2 \times 10^{-3}$, trung bình dưới $2 \times 10^{-4}$.
- Trong báo cáo so sánh, các dòng LayerNorm có sai số trung bình khoảng 0.03–0.06%, thấp hơn nhiều so với các bước xung quanh. LayerNorm còn **kéo sai số tích lũy giảm xuống** sau mỗi khối.

---

← [[09 - Self-attention và softmax]] | Tiếp: [[11 - GELU và residual]] →
