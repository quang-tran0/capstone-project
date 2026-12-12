---
tags: [minilm, fpga, embedding]
---

# Chương 8 — Embedding

← [[07 - Lớp Linear]] | Tiếp: [[09 - Self-attention và softmax]] →

Code: `model/golden/layers/bert_embedding.py`

## 8.1. Công thức gốc

Mỗi token được biểu diễn bằng tổng của ba vector 384 chiều, theo sau là LayerNorm:

$$
x = \operatorname{LayerNorm}\big(E_{\text{word}}[\text{id}] + E_{\text{pos}}[\text{position}] + E_{\text{type}}[\text{type}]\big)
$$

| Bảng | Kích thước | Ý nghĩa |
|---|---|---|
| Từ (word) | $250\,037 \times 384$ | Mỗi token trong từ vựng một vector |
| Vị trí (position) | $512 \times 384$ | Mỗi vị trí trong câu một vector |
| Loại token (token type) | $2 \times 384$ | Câu A / câu B (dự án luôn dùng loại 0) |

## 8.2. Lưu trữ (offline)

Cả ba bảng được lượng tử hóa về INT8 với **mỗi hàng một scale** (xem [[06 - Lượng tử hóa#6.2. Trọng số (offline)]]). Mỗi hàng là vector của một token, nên scale theo hàng giữ được độ chính xác ngay cả với các token có giá trị nhỏ.

## 8.3. Lúc chạy

Đọc một hàng mã INT8 cùng với scale của hàng đó, rồi chuyển sang Q.16:

$$
[e_k] = \operatorname{round\_shift}\!\left(q_k \cdot m,\ n - 16\right)
$$

```python
def _lookup(self, name, ids):
    table = self.tables[name]
    return table.scale[ids].rescale(table.codes[ids], FRAC_BITS).resize(32)
```

Phép nhân là 8 bit × 7 bit. Sau đó ba vector được cộng lại (đều là Q.16 nên chỉ là phép cộng thông thường) và đưa vào LayerNorm:

$$
[x] = [e_{\text{word}}] + [e_{\text{pos}}] + [e_{\text{type}}]
$$

Position ID chỉ là một bộ đếm $0, 1, \dots, L - 1$.

## 8.4. Trong phần cứng

Bảng từ chiếm khoảng **96 MB** (INT8), lớn hơn nhiều so với bộ nhớ on-chip của KV260 (khoảng 2.9 MB). Vì mỗi token chỉ cần đúng một hàng, cách hợp lý là để phần mềm (ARM) tra bảng trong DDR rồi gửi vector xuống, hoặc lấy hàng đó bằng DMA. Hai bảng nhỏ (vị trí, loại token) có thể đặt trong BRAM.

---

← [[07 - Lớp Linear]] | Tiếp: [[09 - Self-attention và softmax]] →
