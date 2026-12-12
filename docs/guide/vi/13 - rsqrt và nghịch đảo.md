---
tags: [minilm, fpga, rsqrt, reciprocal]
---

# Chương 13 — rsqrt và nghịch đảo

← [[12 - Mean pooling và cosine]] | Tiếp: [[14 - Độ rộng bit và ánh xạ lên FPGA]] →

Code: `model/golden/utils/rsqrt.py`, `model/golden/utils/reciprocal.py`

Mô hình cần hai phép toán mà FPGA không có:

| Phép toán | Dùng trong |
|---|---|
| $1/\sqrt{v}$ (rsqrt) | LayerNorm ([[10 - Lớp LayerNorm]]), cosine ([[12 - Mean pooling và cosine]]) |
| $1/v$ (nghịch đảo) | softmax: $1/(127E)$ ([[09 - Self-attention và softmax]]), mean pooling: $1/c$ |

Cả hai dùng chung một công thức: **chuẩn hóa → tra bảng → một bước Newton**. Kết quả là một `Scale` $y \cdot 2^{-s}$ (phần định trị $y$ 17 bit), nên cắm thẳng được vào `rescale`.

Cả hai chỉ chạy **một lần cho mỗi hàng** (mỗi token hoặc mỗi câu), nên không cần nhanh.

## 13.1. Chuẩn hóa: đưa đầu vào về khoảng nhỏ

$v$ có thể là bất kỳ giá trị nào từ 1 đến khoảng $2^{47}$, quá rộng để lập bảng. Giống dấu phẩy động, ta tách $v$ thành phần định trị và số mũ.

**Với rsqrt**, chọn số mũ $E$ **chẵn** để $E/2$ là số nguyên:

$$
v = m \cdot 2^{E}, \quad m \in [1, 4)
\qquad\Rightarrow\qquad
\frac{1}{\sqrt{v}} = \frac{1}{\sqrt{m}} \cdot 2^{-E/2}
$$

**Với nghịch đảo:**

$$
v = m \cdot 2^{p}, \quad m \in [1, 2)
\qquad\Rightarrow\qquad
\frac{1}{v} = \frac{1}{m} \cdot 2^{-p}
$$

Phần $2^{-E/2}$ hoặc $2^{-p}$ chỉ là một phép dịch. Phần còn lại là $1/\sqrt{m}$ hoặc $1/m$ với $m$ trong một khoảng nhỏ.

Số mũ lấy từ một **bộ mã hóa ưu tiên** (`leading_one`): vị trí của bit 1 cao nhất. Ví dụ, nếu $v$ có 40 bit thì $E = 38$ (số chẵn $\le 39$). $m$ thu được bằng một phép dịch và lưu ở Q.16.

## 13.2. Tra bảng

Các bit của $m$ sau bit 1 đầu tiên tạo thành địa chỉ bảng. Mỗi phần tử chứa giá trị tại **tâm** của khoảng tương ứng, nên sai số cân bằng về hai phía.

| | rsqrt | nghịch đảo |
|---|---|---|
| Khoảng của $m$ | $[1, 4)$ | $[1, 2)$ |
| Bước | $1/256$ | $1/256$ |
| Số phần tử | 768 | 256 |
| Giá trị | $2^{16} / \sqrt{m}$ | $2^{16} / m$ |
| Khoảng giá trị | 32 776 – 65 472 | 32 800 – 65 408 |

## 13.3. Một bước Newton

Bảng cho sai số tương đối khoảng $10^{-3}$. Một bước Newton đưa sai số xuống dưới $10^{-4}$ chỉ bằng phép nhân và phép dịch.

**rsqrt** — Newton cho $f(y) = y^{-2} - m$:

$$
y \leftarrow \frac{y \cdot (3 - m y^2)}{2}
$$

Bằng số nguyên (Q.16):

$$
u = (y^2) \gg 16, \qquad t = (m \cdot u) \gg 16, \qquad y \leftarrow \big(y \cdot (3 \cdot 2^{16} - t)\big) \gg 17
$$

**Nghịch đảo** — Newton cho $f(y) = 1/y - m$:

$$
y \leftarrow y \cdot (2 - m y)
$$

$$
t = (m \cdot y) \gg 16, \qquad y \leftarrow \big(y \cdot (2 \cdot 2^{16} - t)\big) \gg 16
$$

Newton hội tụ bậc hai: mỗi bước nhân đôi số bit đúng, từ khoảng 10 (bảng) lên khoảng 17, vừa đủ cho phần định trị 17 bit.

## 13.4. Kết quả

$$
\frac{1}{\sqrt{v}} \approx y \cdot 2^{-(16 + E/2)}, \qquad \frac{1}{v} \approx y \cdot 2^{-(16 + p)}
$$

Nếu đầu vào có bit phần phân ($\text{frac} = f$), hàm sẽ trừ chúng trong số mũ: ví dụ $1/(\text{raw} \cdot 2^{-f}) = 2^{f} / \text{raw}$.

**Ví dụ rsqrt với $v = 1000$:**

| Bước | Giá trị |
|---|---|
| $E$ | 8 (vì $1000 = 3.906 \cdot 2^8$) |
| $m$ | 3.906 (Q.16: 256 000) |
| Địa chỉ bảng | 744 |
| $y_0$ (bảng) | 33 151 |
| $y_1$ (sau Newton) | 33 159 |
| $y_1 \cdot 2^{-20}$ | 0.0316229 |
| $1/\sqrt{1000}$ chính xác | 0.0316228 |

**Ví dụ trong LayerNorm** ([[10 - Lớp LayerNorm#Bước 5 - căn bậc hai nghịch đảo của S]]): $S = 718\,860\,868\,128$ cho $1/\sqrt{S} \approx 40525 \cdot 2^{-35}$.

## 13.5. Độ chính xác

| Hàm | Sai số tương đối lớn nhất |
|---|---|
| rsqrt | $3.6 \times 10^{-5}$ |
| nghịch đảo | $2.9 \times 10^{-5}$ |

Đã thử trên 100 000 giá trị ngẫu nhiên, tới $2^{47}$ (rsqrt) và $2^{40}$ (nghịch đảo).

---

← [[12 - Mean pooling và cosine]] | Tiếp: [[14 - Độ rộng bit và ánh xạ lên FPGA]] →
