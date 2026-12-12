---
tags: [minilm, fpga, quantization]
---

# Chương 6 — Lượng tử hóa

← [[05 - Lưu trữ số]] | Tiếp: [[07 - Lớp Linear]] →

Code: `model/golden/utils/int_quantize.py`, `model/golden/hwtypes/scale.py`

**Lượng tử hóa** (quantization) chuyển một tensor thành các mã INT8 kèm scale. Chương này trả lời ba câu hỏi: chọn scale thế nào, tính mã thế nào, và những phần tử nào dùng chung một scale.

## 6.1. Nguyên tắc chung

Lượng tử hóa là **đối xứng**: scale được chọn sao cho phần tử có giá trị tuyệt đối lớn nhất (giá trị **đỉnh**, peak) ánh xạ thành mã 127:

$$
S \approx \frac{\text{peak}}{127}, \qquad x_q = \operatorname{round}\!\left(\frac{x}{S}\right) \in [-127, 127]
$$

Vì $S$ phải có dạng $m \cdot 2^{-n}$, ta chọn $n$ lớn nhất sao cho $m$ vẫn vừa 7 bit, và **làm tròn $m$ lên**. Làm tròn lên bảo đảm $S \ge \text{peak}/127$, nên phần tử lớn nhất nhận mã $\le 127$: không có gì bị cắt, và sai số luôn $\le$ ½ bước.

## 6.2. Trọng số (offline)

Hàm `quantize_weight`. Được phép dùng float vì hàm này chỉ chạy một lần trên PC.

Với mỗi cột $j$ của trọng số:

$$
s = \frac{\max |W_{:,j}|}{127}, \qquad
n_j = \max\left\{ n \le 31 \;\middle|\; \lceil s \cdot 2^{n} \rceil \le 127 \right\}, \qquad
m_j = \left\lceil s \cdot 2^{n_j} \right\rceil
$$

$$
W_{q,kj} = \operatorname{clip}\!\left(\operatorname{rint}\!\left(\frac{W_{kj}}{m_j 2^{-n_j}}\right), -127, 127\right)
$$

Các bảng embedding được xử lý tương tự, nhưng theo từng hàng.

## 6.3. Activation (lúc chạy)

Hàm `quantize`. Chạy trên FPGA cho từng token, nên **chỉ dùng số nguyên**. Đầu vào là một hàng $x$ ở Q.16.

**Bước 1 — Tìm giá trị đỉnh:** $P = \max_k |x_k|$ (cây so sánh).

**Bước 2 — Chia cho 127 bằng một phép nhân.** Không có bộ chia, nên ta nhân với hằng số $R = \lceil 2^{24} / 127 \rceil = 132\,105$:

$$
P \cdot R \approx \frac{P}{127} \cdot 2^{24}
$$

**Bước 3 — Chọn $n$.** Với mỗi $n$ từ 0 đến 31, tính một ứng viên $m(n)$ bằng phép dịch phải có làm tròn lên:

$$
m(n) = \left\lceil P \cdot R \cdot 2^{n - 40} \right\rceil
$$

($40 = 16 + 24$: 16 bit phần phân của Q.16 và 24 bit của $R$.) Lấy $n$ lớn nhất có $m(n) \le 127$. Trong phần cứng, 32 phép dịch chạy song song, theo sau là một **bộ mã hóa ưu tiên**. Nếu $P = 0$, đặt $m = 1$, $n = 31$.

**Bước 4 — Tính mã mà không cần phép chia.** Ta cần $x / S = x \cdot 2^{n} / m$. Phép chia cho $m$ được thay bằng việc tra một ROM nghịch đảo 128 phần tử:

$$
\mathrm{RECIP}[m] = \operatorname{round}\!\left(\frac{2^{22}}{m}\right), \qquad
x_{q,k} = \operatorname{clip}\!\Big(\operatorname{round\_shift}\!\left(x_k \cdot \mathrm{RECIP}[m],\ 22 + 16 - n\right),\ -127,\ 127\Big)
$$

### Ví dụ (token thứ 2 của câu "Xin chào FPGA", trước $W_Q$ ở lớp 0)

| Đại lượng | Giá trị |
| --- | --- |
| Giá trị đỉnh $P$ | 2.3419 |
| $P / 127$ | 0.018440 |
| Scale được chọn | $m = 76$, $n = 12$: $76 \cdot 2^{-12} = 0.018555$ (≥ 0.018440 do làm tròn lên) |
| $x$ (thực) | 0.3725, −1.1585, 0.0268, −0.3948, −1.0497, −0.8299 |
| Mã INT8 | 20, −62, 1, −21, −57, −45 |

Kiểm tra: $20 \times 0.018555 = 0.371 \approx 0.3725$.

## 6.4. Scale bao phủ trục nào

| Tensor | Mỗi scale ứng với | Shape của $(m, n)$ |
|---|---|---|
| Trọng số `Linear` | cột (kênh đầu ra) | $(1, \text{out})$ |
| Bảng embedding | hàng (token ID) | $(V, 1)$ |
| Đầu vào `Linear` | token | $(B, L, 1)$ |
| $Q$, $K$ trong attention | token × head | $(B, H, L, 1)$ |
| $V$ trong attention | kênh × head | $(B, H, 1, D)$ |

**Quy tắc:** scale phải nằm **ngoài tổng** của phép nhân ma trận. Với $y = XW$, tổng chạy theo $k$:

$$
y_{ij} = \sum_k x_{ik} W_{kj} \approx S_{x,i} S_{w,j} \sum_k x_{q,ik} W_{q,kj}
$$

Scale có thể phụ thuộc vào hàng $i$ của $X$ và cột $j$ của $W$, nhưng không được phụ thuộc vào $k$. Với context $PV$ trong attention, tổng chạy theo token, nên $V$ cần scale theo kênh chứ không theo token.

## 6.5. Vì sao không dùng một scale cho cả tensor

Activation của transformer có một vài **kênh ngoại lai** (outlier) lớn hơn phần còn lại hàng chục lần. Nếu dùng một scale cho cả tensor, scale sẽ bị các kênh ngoại lai kéo lên, và các giá trị bình thường chỉ dùng được vài mức INT8.

Thí nghiệm chèn lượng tử hóa mô phỏng vào PyTorch (cosine so với mô hình float):

| Phương án | Cosine nhỏ nhất | Sai số điểm lớn nhất |
|---|---|---|
| INT8 với một scale cho mỗi tensor (thiết kế cũ) | 0.849 | 0.119 |
| Giữ đầu ra `Linear` ở dạng rộng | 0.920 | 0.109 |
| + trọng số theo kênh | 0.958 | 0.052 |
| **+ activation theo token** | **0.998** | **0.010** |

---

← [[05 - Lưu trữ số]] | Tiếp: [[07 - Lớp Linear]] →
