---
tags: [minilm, fpga, hwtypes]
---

# Chương 3 — Kiểu dữ liệu phần cứng `Fixed`

← [[02 - Số dấu phẩy tĩnh và định dạng Q]] | Tiếp: [[04 - Hệ số scale m·2^-n]] →

Code: `model/golden/hwtypes/fixed.py`

## 3.1. Vì sao cần một kiểu dữ liệu riêng

Nếu viết mô hình bằng mảng NumPy `int64`, mọi giá trị đều có 64 bit và không ai biết một tín hiệu thực sự cần bao nhiêu bit. Một phép nhân có thể sinh ra 55 bit mà không ai để ý, và việc tràn thanh ghi 32 bit chỉ bị phát hiện khi viết RTL.

`Fixed` giải quyết vấn đề này: mỗi mảng mang theo **định dạng thanh ghi** của nó, và mỗi phép toán tính độ rộng của kết quả theo quy tắc HDL.

## 3.2. Cấu trúc

```python
Fixed(raw, bits, frac=0, signed=True, overflow="error", name=None)
```

| Thuộc tính | Ý nghĩa |
| --- | --- |
| `raw` | Các giá trị nguyên (lưu dạng `np.int64` để NumPy không tràn trong lúc tính) |
| `bits` | Độ rộng thanh ghi, kể cả bit dấu (từ 1 đến 63) |
| `signed` | Có dấu (bù hai) hoặc không dấu |
| `frac` | Số bit phần phân: giá trị thực $= \text{raw} \cdot 2^{-\text{frac}}$ |

Định dạng chỉ là metadata. Mọi phép toán đều làm việc trên `raw`, đúng như RTL làm việc trên bit.

**Tạo giá trị:**

| Hàm tạo | Dùng khi |
| --- | --- |
| `Fixed(raw, bits, frac, signed)` | Đã có sẵn các giá trị nguyên |
| `Fixed.from_float(x, bits, frac)` | Offline: làm tròn giá trị thực về mã gần nhất (bias, gamma, beta) |
| `Fixed.const(v)` | Hằng số; tự chọn độ rộng nhỏ nhất đủ chứa |
| `x.to_float()` | Chỉ để debug và trace |

**Các kiểu định nghĩa sẵn:**

| Kiểu | Định dạng |
|---|---|
| `Int8`, `Int16`, `Int32` | có dấu, 8 / 16 / 32 bit |
| `UInt8` | không dấu 8 bit |
| `Q16` | có dấu 32 bit, 16 bit phần phân |

Kiểu mới được tạo bằng `fixed_type`:

```python
from model.golden.hwtypes import Int8, Q16, fixed_type

a = Int8([100, -50])
x = Q16.from_float([1.5, -0.25])        # raw = [98304, -16384]
UInt5 = fixed_type("UInt5", 5, signed=False)
```

## 3.3. Các phép toán và độ rộng kết quả

Các toán tử được nạp chồng. Kết quả **luôn đủ bit** và không bao giờ bị cắt ngầm:

| Phép toán | Độ rộng kết quả | `frac` của kết quả |
|---|---|---|
| `a + b`, `a - b` | rộng hơn toán hạng rộng hơn một bit | hai bên phải bằng nhau, nếu không sẽ báo lỗi |
| `-a` | thêm một bit | không đổi |
| `abs(a)` | không đổi, kết quả không dấu | không đổi |
| `a * b` | `a.bits + b.bits` | `a.frac + b.frac` |
| `a @ b` (MAC trên $K$ phần tử) | `a.bits + b.bits` $+ \lceil \log_2 K \rceil$ | cộng lại |
| `a.sum(axis)` trên $n$ phần tử | `bits` $+ \lceil \log_2 n \rceil$ | không đổi |
| `a.max()`, `a.min()` | không đổi | không đổi |

```python
a, b = Int8([-128, 127]), Int8([127, -128])
(a + b).bits     # 9
(a * b).bits     # 16
acc = Int8(...) @ Int8(...)   # K = 384 -> 8 + 8 + 9 = 25 bit
```

**Cộng hai số có `frac` khác nhau sẽ báo lỗi.** Đây là chủ ý: trong phần cứng, người thiết kế phải gióng dấu phẩy nhị phân một cách tường minh, nên mô hình cũng bắt buộc như vậy.

**Trộn có dấu và không dấu:** kết quả là có dấu nếu một trong hai toán hạng có dấu. Số không dấu $u$ bit được xem như số có dấu $(u + 1)$ bit.

**Hằng số Python** hoạt động như literal trong HDL: với phép cộng, chúng lấy `frac` của toán hạng còn lại; với phép nhân, chúng là số nguyên thuần.

## 3.4. Phép dịch

| Phép toán | Ý nghĩa | `frac` của kết quả |
|---|---|---|
| `a >> k`, `a << k` | Dịch bit thô (`>>` làm tròn xuống) | không đổi |
| `a.round_shift(k)` | Dịch phải, làm tròn nửa lên; $k < 0$ thì dịch trái | `frac - k` |
| `a.floor_shift(k)` | Dịch phải, làm tròn xuống; $k < 0$ thì dịch trái | `frac - k` |
| `a & mask` | Giữ các bit thấp | không đổi |

Hai nhóm này ứng với hai ý nghĩa của phép dịch trong [[02 - Số dấu phẩy tĩnh và định dạng Q#2.3. Dịch bit]]:

- `>>`, `<<` **chia/nhân cho $2^k$**: giữ nguyên `frac`, giá trị thay đổi.
- `round_shift`, `floor_shift` **đổi định dạng**: giữ nguyên giá trị, `frac` giảm đi $k$.

```python
x = Q16.from_float([1.5])                    # frac 16
y = Fixed.from_float([0.5], 16, frac=13)     # frac 13
p = x * y                                    # 48 bit, frac 29
p.round_shift(13).to_float()                 # [0.75], frac 16
```

Khi lượng dịch là một mảng (mỗi phần tử dịch khác nhau), không có một `frac` duy nhất để suy ra, nên phải truyền tường minh `frac=` của kết quả.

## 3.5. Khai báo thanh ghi bằng resize

```python
acc = (x.codes @ w.codes).resize(32, name="accumulator")
```

`resize` là nơi **khai báo một thanh ghi có độ rộng cố định**. Nếu dữ liệu không vừa:

| `overflow` | Hành vi |
|---|---|
| `"error"` (mặc định) | Phát sinh `OverflowError` kèm tên thanh ghi và số bit thực sự cần |
| `"wrap"` | Bỏ các bit cao (quấn vòng bù hai, giống phần cứng thật) |
| `"saturate"` | Kẹp về giá trị lớn nhất / nhỏ nhất |

```python
Int8([128])                            # OverflowError
Int8([128, -129], overflow="wrap")     # [-128, 127]
Int8([300, -300], overflow="saturate") # [127, -128]
```

Quy trình làm việc: các phép toán tính kết quả với đầy đủ độ rộng, và ở chỗ nào phần cứng có thanh ghi thì gọi `resize`. Nhờ vậy mô hình bắt được mọi trường hợp tràn số ngay khi chạy.

Hai hàm phụ trợ: `with_frac(f)` diễn giải lại `frac` mà không đổi bit nào; `required_bits()` cho biết dữ liệu hiện tại thực sự cần bao nhiêu bit.

## 3.6. Các khối logic nhỏ

| Hàm | Phần cứng tương đương |
|---|---|
| `x.clip(lo, hi)` | Bộ bão hòa; độ rộng thu lại vừa đủ cho $[lo, hi]$ |
| `where(cond, a, b)` | Bộ chọn kênh (multiplexer) |
| `leading_one(x)` | Bộ mã hóa ưu tiên: số bit cần để biểu diễn $x \ge 0$ |
| `lut[address]` | Đọc ROM/LUT; địa chỉ ngoài phạm vi sẽ phát sinh `IndexError` |
| `x.max(axis, where=mask)` | Cây so sánh bỏ qua các phần tử bị che |

## 3.7. Giới hạn

- Độ rộng tối đa là 63 bit (giới hạn của `int64`). Nếu quy tắc cho ra hơn 63 bit, `Fixed` dùng độ rộng thực tế của dữ liệu; nếu dữ liệu thực sự cần hơn 63 bit thì báo lỗi.
- Với phép dịch theo một mảng lượng dịch, độ rộng kết quả được suy ra từ khoảng các lượng dịch có mặt trong dữ liệu, chứ không từ độ rộng khai báo của chúng. Các thanh ghi khai báo bằng `resize` luôn được kiểm tra nghiêm ngặt.

---

← [[02 - Số dấu phẩy tĩnh và định dạng Q]] | Tiếp: [[04 - Hệ số scale m·2^-n]] →
