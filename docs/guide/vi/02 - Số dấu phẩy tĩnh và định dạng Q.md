---
tags: [minilm, fpga, fixed-point]
---

# Chương 2 — Số dấu phẩy tĩnh và định dạng Q

← [[01 - Tổng quan]] | Tiếp: [[03 - Kiểu dữ liệu phần cứng Fixed]] →

Chương này giải thích cách biểu diễn số thực bằng số nguyên, nền tảng của mọi chương sau.

## 2.1. Định dạng Q

Một số nguyên $X$ ở **định dạng Q.$f$** biểu diễn giá trị thực

$$
x = X \cdot 2^{-f}
$$

$f$ là số **bit phần phân**. Có thể hình dung dấu phẩy nhị phân được cố định ngay trước $f$ bit cuối, do đó có tên **dấu phẩy tĩnh** (fixed-point).

| Giá trị thực | Q.16 (số nguyên lưu trữ) | Cách tính |
|---|---|---|
| 1.0 | 65 536 | $1 \cdot 2^{16}$ |
| 1.5 | 98 304 | $1.5 \cdot 2^{16}$ |
| −0.25 | −16 384 | $-0.25 \cdot 2^{16}$ |
| 0.0000153 | 1 | bước nhỏ nhất $2^{-16}$ |

Dự án dùng **Q.16 trong thanh ghi có dấu 32 bit** cho hầu hết các tensor. Khoảng biểu diễn được là $[-32768, 32768)$ với bước $2^{-16} \approx 1.5 \times 10^{-5}$.

## 2.2. Phép cộng và phép nhân trong định dạng Q

**Phép cộng:** hai số cùng Q.$f$ được cộng như số nguyên thông thường, và kết quả vẫn là Q.$f$:

$$
X_1 2^{-f} + X_2 2^{-f} = (X_1 + X_2) 2^{-f}
$$

Nếu hai $f$ khác nhau, phải dịch một trong hai số trước, giống như khi cộng tay phải gióng thẳng dấu phẩy thập phân.

**Phép nhân:** số bit phần phân được cộng lại:

$$
(X_1 2^{-f_1}) \cdot (X_2 2^{-f_2}) = (X_1 X_2) \cdot 2^{-(f_1 + f_2)}
$$

Ví dụ: Q.16 × Q.15 cho Q.31. Muốn trở lại Q.16, dịch phải 15 bit.

## 2.3. Dịch bit

Dịch phải $k$ bit là chia cho $2^k$; dịch trái là nhân với $2^k$. Trên FPGA, phép dịch gần như miễn phí (chỉ là nối dây, hoặc một bộ chọn kênh).

Một phép dịch có thể mang hai ý nghĩa khác nhau:

| Ý nghĩa | Tác dụng | Ví dụ |
|---|---|---|
| **Đổi định dạng** | Giá trị thực không đổi, chỉ mất độ chính xác | Q.31 dịch phải 15 → Q.16 |
| **Chia cho $2^k$** | Định dạng không đổi, giá trị nhỏ đi | Thu nhỏ một vector để vừa 18 bit |

## 2.4. Làm tròn khi dịch

Phép dịch phải thông thường (`>>`) **làm tròn xuống** (về phía $-\infty$): $7 \gg 1 = 3$, $-7 \gg 1 = -4$. Sai số có thể gần 1 LSB và luôn lệch về một phía.

Dự án dùng **làm tròn nửa lên** (round half up): cộng thêm nửa bước trước khi dịch:

$$
\operatorname{round\_shift}(x, k) =
\begin{cases}
\left(x + 2^{k-1}\right) \gg k & k > 0 \\
x & k = 0 \\
x \ll (-k) & k < 0
\end{cases}
$$

Sai số lớn nhất giảm còn ½ LSB. Trong phần cứng, việc này chỉ thêm một bộ cộng hằng số.

| $x$ | $x \gg 1$ (làm tròn xuống) | $\operatorname{round\_shift}(x, 1)$ |
|---|---|---|
| 3 | 1 | 2 |
| −3 | −2 | −1 |
| 5 | 2 | 3 |

Ngoài ra còn có **làm tròn lên** (ceiling): $\lceil x / 2^k \rceil = (x + 2^k - 1) \gg k$, được dùng khi chọn scale (xem [[06 - Lượng tử hóa]]).

## 2.5. Độ rộng bit

Mỗi phép toán đều làm tăng số bit:

| Phép toán | Cần |
|---|---|
| Cộng hai số $b$ bit | thêm 1 bit |
| Nhân $a$ bit với $b$ bit | $a + b$ bit |
| Tích lũy $K$ số | thêm $\lceil \log_2 K \rceil$ bit |

Ví dụ: tích INT8 × INT8 cần 16 bit; tích lũy 384 tích như vậy cần $16 + 9 = 25$ bit.

Trên FPGA, mỗi thanh ghi có độ rộng cố định. Giá trị vượt quá độ rộng đó sẽ **tràn số**: các bit cao bị mất và kết quả sai hoàn toàn. Vì vậy phải biết trước độ rộng của mọi tín hiệu. Đây là lý do lớp `Fixed` ở chương sau tồn tại.

## 2.6. Có dấu và không dấu

- **Có dấu** (bù hai), $b$ bit: khoảng $[-2^{b-1}, 2^{b-1} - 1]$. Ví dụ INT8: $[-128, 127]$.
- **Không dấu**, $b$ bit: khoảng $[0, 2^b - 1]$. Ví dụ UINT5: $[0, 31]$.

Các mã INT8 của dự án dùng khoảng **đối xứng** $[-127, 127]$, bỏ giá trị $-128$, nhờ đó giá trị tuyệt đối luôn vừa 7 bit.

---

← [[01 - Tổng quan]] | Tiếp: [[03 - Kiểu dữ liệu phần cứng Fixed]] →
