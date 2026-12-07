---
tags: [minilm, fpga, data]
---

# Chương 5 — Lưu trữ số

← [[04 - Hệ số scale m·2^-n]] | Tiếp: [[06 - Lượng tử hóa]] →

## 5.1. Hai loại tensor

Mô hình chỉ lưu số theo hai cách:

| Loại | Định dạng | Dùng cho |
| --- | --- | --- |
| **Rộng** | `Q16`: có dấu 32 bit, 16 bit phần phân | Luồng residual, đầu ra `Linear`, LayerNorm, GELU, pooling, bias, beta |
| **Hẹp** | `QTensor`: mã INT8 $[-127, 127]$ + `Scale` $m \cdot 2^{-n}$ | **Chỉ** làm đầu vào cho phép nhân ma trận |

```mermaid
flowchart LR
    W["Tensor rộng<br/>Q.16, 32 bit"] -->|"lượng tử hóa"| N["Tensor hẹp<br/>INT8 + scale"]
    N -->|"nhân ma trận<br/>INT8 × INT8"| A["Bộ tích lũy<br/>số nguyên"]
    A -->|"rescale<br/>× m, dịch n"| W
```

**Tensor rộng** dùng chung một đơn vị là $2^{-16}$, nên phép cộng residual chỉ là phép cộng số nguyên thông thường, không cần căn chỉnh scale. Q.16 trong 32 bit chứa được mọi activation của MiniLM (từ hàng chục đến hàng trăm) mà vẫn chính xác đến $1.5 \times 10^{-5}$.

**Tensor hẹp** chỉ tồn tại ngay trước một phép nhân ma trận. Lý do: systolic array thực hiện phép nhân INT8 × INT8 rất rẻ (một DSP có thể làm được hai phép), trong khi phép nhân 32 × 32 bit tốn nhiều DSP. Ngay sau phép nhân, kết quả được chuyển về Q.16.

## 5.2. Trọng số và hằng số (tính offline)

| Dữ liệu | Lưu dưới dạng | Scale |
| --- | --- | --- |
| Trọng số `Linear` $(K, \text{out})$ | INT8 | mỗi **cột** (kênh đầu ra) một scale, shape $(1, \text{out})$ |
| Các bảng embedding (từ, vị trí, loại token) | INT8 | mỗi **hàng** (token) một scale, shape $(V, 1)$ |
| Bias của `Linear` | Q.16, 32 bit | — |
| $\gamma$ của LayerNorm | $G = \gamma \sqrt{384}$ ở Q.10, 18 bit | — |
| $\beta$ của LayerNorm | Q.16, 32 bit | — |
| $1/\sqrt{32}$ (attention) | `Scale.const(5793, 15)` | — |
| $\log_2 e$ (softmax) | 47 274 ở Q.15 | — |
| Các bảng tra (exp2, GELU, rsqrt, nghịch đảo, $1/m$) | `Fixed` không dấu | — |

Chi tiết các bảng tra nằm trong [[14 - Độ rộng bit và ánh xạ lên FPGA]].

## 5.3. Cách lưu từng scale

Một scale là **hai số nguyên riêng biệt**, $m$ (7 bit) và $n$ (5 bit), không gộp thành một số thực. Trong NumPy, chúng là hai mảng `Fixed` có shape broadcast trực tiếp với tensor:

| Tensor | Shape của mã | Shape của $m$, $n$ |
| --- | --- | --- |
| Trọng số `Linear` $(384, 1536)$ | $(384, 1536)$ | $(1, 1536)$ |
| Bảng word embedding | $(250\,037, 384)$ | $(250\,037, 1)$ |
| Đầu vào `Linear` lúc chạy $(B, L, 384)$ | $(B, L, 384)$ | $(B, L, 1)$ |

Scale của trọng số được tính offline và lưu cùng trọng số. Scale của activation **không được lưu**: chúng được tính lại từ dữ liệu trong mỗi lần chạy (xem [[06 - Lượng tử hóa#6.3. Activation (lúc chạy)]]).

Ma trận scale đầy đủ (ví dụ $7 \times 384$ cho một `Linear`) không bao giờ được lưu; nó chỉ xuất hiện qua broadcast trong lúc tính.

Trong phần cứng, $m$ và $n$ có thể được ghép thành một word 12 bit bằng `Scale.pack()`.

## 5.4. Bias được lưu ở Q.16

Lượng tử hóa INT8 thông dụng (TFLite, PyTorch) lưu bias dưới dạng INT32 theo scale của bộ tích lũy, $b_{int32} = \operatorname{round}(b / (S_x S_w))$, rồi cộng thẳng vào bộ tích lũy. Cách đó đòi hỏi phải biết trước $S_x$.

Ở đây, $S_x$ được tính **lúc chạy, theo từng token**, với giá trị khác nhau cho mỗi token. Theo cách thông dụng, mỗi token sẽ cần một bản bias riêng, và không thể tính trước các bản này.

Vì vậy bias được lưu ở **Q.16** (mỗi kênh một giá trị; với MiniLM chỉ cần 18 bit) và được cộng **sau khi** kết quả nhân ma trận đã chuyển về Q.16:

$$
y_{q16} = \operatorname{round\_shift}\!\big(\mathrm{acc} \cdot m_x m_w,\ n_x + n_w - 16\big) + b_{q16}
$$

Cái giá phải trả: bias chỉ chính xác đến $2^{-16}$, và phần cứng cần một bộ cộng sau bộ dịch.

## 5.5. Ranh giới với phần mềm

Bên trong mô hình, mọi thứ đều là `Fixed`. Ở hai đầu:

- Mô hình trả về một **mảng `np.int32` thô** ở Q.16, shape $(B, 384)$, đúng thứ FPGA gửi lại cho CPU.
- Hàm cosine nhận các mảng Q.16 và trả về **`np.int32` thô ở Q.15**.

---

← [[04 - Hệ số scale m·2^-n]] | Tiếp: [[06 - Lượng tử hóa]] →
