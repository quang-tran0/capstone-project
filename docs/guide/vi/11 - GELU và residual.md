---
tags: [minilm, fpga, gelu, residual]
---

# Chương 11 — GELU và residual

← [[10 - Lớp LayerNorm]] | Tiếp: [[12 - Mean pooling và cosine]] →

Code: `model/golden/utils/gelu.py`, `model/golden/layers/feed_forward.py`, `model/golden/layers/attention_output.py`

## 11.1. Khối FFN

Mỗi lớp encoder có một khối feed-forward:

```mermaid
flowchart LR
    H["h (Q.16, 384)"] --> D1["dense1<br/>384 → 1536"]
    D1 --> G["GELU"]
    G --> D2["dense2<br/>1536 → 384"]
    D2 --> ADD(("+"))
    H --> ADD
    ADD --> LN["LayerNorm"]
```

Hai lớp dense là `Linear` ([[07 - Lớp Linear]]) và LayerNorm nằm trong [[10 - Lớp LayerNorm]]. Chương này nói về hai phần còn lại: GELU và phép cộng residual.

## 11.2. GELU

### Công thức gốc

$$
\operatorname{GELU}(x) = x \cdot \Phi(x), \qquad \Phi(x) = \tfrac{1}{2}\left(1 + \operatorname{erf}\!\left(\frac{x}{\sqrt{2}}\right)\right)
$$

$\Phi$ là hàm phân phối tích lũy của phân phối chuẩn tắc. `erf` không thể tính bằng một vài phép toán số nguyên.

### Ý tưởng: tra $\Phi$, rồi nhân với $x$

$\Phi$ có hai tính chất thuận lợi:

- **Trơn**: bảng có bước nhỏ là đủ chính xác.
- **Bị chặn trong $[0, 1]$**: ngoài $[-8, 8)$, $\Phi$ gần như bằng 0 hoặc 1.

Vì vậy chỉ cần một bảng $\Phi$ trên $[-8, 8)$ với bước $2^{-6}$: **1024 phần tử**, mỗi phần tử 16 bit ở Q.15 (vừa một BRAM18):

$$
\mathrm{PHI}[i] = \operatorname{round}\!\left(2^{15} \cdot \Phi\!\left(\frac{i - 512}{64}\right)\right), \qquad i = 0..1023
$$

### Lúc chạy

**Địa chỉ:** đổi $x$ (Q.16) sang các bước $1/64$, cộng 512 để chỉ số không âm, và bão hòa theo kích thước bảng:

$$
\mathrm{idx} = \operatorname{clip}\!\Big(\operatorname{round\_shift}([x],\ 16 - 6) + 512,\ 0,\ 1023\Big)
$$

**Nhân với $x$:** $[x]$ ở Q.16, $\mathrm{PHI}$ ở Q.15, tích ở Q.31; dịch 15 bit để được Q.16:

$$
[\operatorname{GELU}(x)] = \operatorname{round\_shift}\!\left([x] \cdot \mathrm{PHI}[\mathrm{idx}],\ 15\right)
$$

```python
address = (x.round_shift(x.frac - 6) + 512).clip(0, len(lut) - 1)
return (x * lut[address]).round_shift(lut.frac)
```

Ngoài $[-8, 8)$, địa chỉ bị kẹp về phần tử đầu hoặc cuối, tức là $\Phi = 0$ (GELU = 0) hoặc $\Phi = 1$ (GELU = $x$). Kết quả vẫn đúng.

GELU lấy **trực tiếp đầu ra Q.16 của dense1**, trước mọi phép làm tròn INT8, nên không mất thêm độ chính xác. Kết quả được lưu trong thanh ghi Q.16 32 bit. Sai số tuyệt đối lớn nhất đo được trên $[-12, 12]$ là khoảng $1.9 \times 10^{-3}$.

## 11.3. Phép cộng residual

Cả attention và FFN đều kết thúc bằng một phép cộng residual:

$$
[h'] = [\operatorname{dense}(\cdot)] + [h]
$$

Cả hai toán hạng đều là **Q.16**, nên đây chỉ là phép cộng số nguyên 32 bit cho kết quả 33 bit. Không cần căn chỉnh scale. Đây là lợi ích chính của việc giữ mọi tensor rộng ở cùng một định dạng ([[05 - Lưu trữ số#5.1. Hai loại tensor]]).

Kết quả 33 bit đi thẳng vào LayerNorm, khối này không phụ thuộc vào scale đầu vào nên chấp nhận mọi độ rộng.

---

← [[10 - Lớp LayerNorm]] | Tiếp: [[12 - Mean pooling và cosine]] →
