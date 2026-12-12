---
tags: [minilm, fpga, pooling, cosine, rag]
---

# Chương 12 — Mean pooling và cosine

← [[11 - GELU và residual]] | Tiếp: [[13 - rsqrt và nghịch đảo]] →

Code: `model/golden/layers/mean_pooling.py`, `model/golden/utils/similarity.py`

Sau 12 lớp encoder, mỗi token có một vector 384 chiều. Chương này gộp chúng thành **một vector cho mỗi câu**, rồi so sánh hai câu bằng cosine để có điểm RAG.

## 12.1. Mean pooling

### Công thức gốc

$$
\bar{h}_d = \frac{1}{c} \sum_{i:\,M_i = 1} h_{id}, \qquad c = \sum_i M_i
$$

Đây là trung bình của các token thật ($M_i = 1$), bỏ qua padding.

### Lúc chạy

1. **Tổng số nguyên** của các token có mask = 1: $\Sigma_d = \sum_i M_i [h_{id}]$ (Q.16).
2. **Nhân với nghịch đảo của số token.** $1/c$ là một `Scale` lấy từ `reciprocal_fixed` ([[13 - rsqrt và nghịch đảo]]), không cần phép chia:

```python
inverse_count = reciprocal_fixed(counts, self.reciprocal_lut)
return inverse_count.rescale(summed, 16)          # Q.16
```

$$
[\bar{h}_d] = \operatorname{round\_shift}(\Sigma_d \cdot y,\ s), \qquad \frac{1}{c} \approx y \cdot 2^{-s}
$$

Kết quả là **sentence embedding** ở Q.16, lưu trong thanh ghi 32 bit, shape $(B, 384)$. Đây là thứ FPGA gửi lại cho phần mềm.

## 12.2. Cosine (điểm RAG)

### Công thức gốc

$$
\operatorname{score}(a, b) = \frac{a \cdot b}{\lVert a \rVert\, \lVert b \rVert} \in [-1, 1]
$$

Điểm càng gần 1 thì nghĩa càng gần nhau. Điểm âm chỉ đơn giản nghĩa là không liên quan.

### Bước 1 — Thu nhỏ mỗi vector về 16 bit

Giống bước 3 của [[10 - Lớp LayerNorm]]: dịch cả vector để phần tử lớn nhất vừa khít 16 bit có dấu:

$$
\hat{a} = a \gg k_a, \qquad k_a = \max\!\big(\operatorname{leading\_one}(\max |a|) + 1 - 16,\ 0\big)
$$

Scale của mỗi vector **triệt tiêu** trong cosine (tử số và mẫu số bị chia cho cùng một thừa số), nên phép dịch không làm thay đổi kết quả.

### Bước 2 — Tích vô hướng và chuẩn

$$
\mathrm{dot} = \sum_d \hat{a}_d \hat{b}_d, \qquad
\frac{1}{\lVert \hat{a} \rVert} \approx y_a \cdot 2^{-s_a}, \qquad
\frac{1}{\lVert \hat{b} \rVert} \approx y_b \cdot 2^{-s_b}
$$

Hai giá trị nghịch đảo của chuẩn đến từ `rsqrt_fixed` áp dụng lên $\sum \hat a^2$ và $\sum \hat b^2$.

### Bước 3 — Chia lần lượt từng chuẩn

Chia cho $\lVert \hat{a} \rVert$ trước để giá trị trung gian không vượt quá 64 bit, rồi mới chia cho $\lVert \hat{b} \rVert$:

```python
partial = inverse_a.rescale(dot, frac=15)
score = inverse_b.rescale(partial, frac=15)       # Q.15, thanh ghi 17 bit
```

Kết quả ở **Q.15**: điểm nằm trong $[-1, 1]$, nên cần 17 bit có dấu.

### Lưu ý cho hệ thống RAG

Các vector tài liệu có thể được **chuẩn hóa trước** khi xây dựng chỉ mục (chia cho độ dài của chúng một lần). Khi truy vấn, chỉ còn tích vô hướng và một phép rsqrt cho câu truy vấn.

## 12.3. Kết quả ví dụ

Câu truy vấn "Hợp đồng bị vô hiệu khi nào?", một vài đoạn văn:

| Đoạn văn | PyTorch | NumPy | Sai số |
|---|---|---|---|
| Thời hiệu khởi kiện tranh chấp hợp đồng … | 0.55283 | 0.55554 | 0.0027 |
| Giao dịch dân sự của người chưa thành niên … bị tuyên vô hiệu … | 0.48071 | 0.46857 | 0.0121 |
| Theo Bộ luật Dân sự, hợp đồng là sự thỏa thuận … | 0.46739 | 0.46552 | 0.0019 |
| Python là một ngôn ngữ lập trình phổ biến … | −0.21374 | −0.21906 | 0.0053 |

Điểm âm như −0.21 là bình thường với một đoạn văn không liên quan.

---

← [[11 - GELU và residual]] | Tiếp: [[13 - rsqrt và nghịch đảo]] →
