---
tags: [minilm, fpga, rtl, kv260]
---

# Chương 14 — Độ rộng bit và ánh xạ lên FPGA

← [[13 - rsqrt và nghịch đảo]] | Tiếp: [[15 - Kiểm chứng và độ chính xác]] →

Chương này tổng hợp mọi thanh ghi, bảng tra và yêu cầu bộ nhớ, đồng thời đánh giá việc ánh xạ đường dữ liệu lên FPGA KV260 (linh kiện `xck26-sfvc784-2LV-c`).

> [!warning] Đánh giá trên giấy
> Phần này dựa trên mô hình NumPy. Chưa có RTL và chưa chạy Vivado, nên chưa có số liệu timing hay tài nguyên. Mỗi module RTL phải qua kiểm tra timing và utilization sau place-and-route thì mới được xem là hoàn tất. Trạng thái từng module được theo dõi trong [[00 - Hardware Index]].

## 14.1. Kết luận chung

Đường dữ liệu **có thể hiện thực trên FPGA**: nó chỉ dùng phép nhân, cộng, dịch, so sánh và tra bảng, đúng những việc FPGA làm tốt. Có bốn điểm cần lưu ý trước khi viết RTL (mục 14.5).

## 14.2. Các thanh ghi đã khai báo

Mỗi dòng dưới đây là một lời gọi `resize` trong mô hình ([[03 - Kiểu dữ liệu phần cứng Fixed#3.5. Khai báo thanh ghi bằng resize]]). Nếu dữ liệu không vừa, mô hình báo lỗi ngay.

| Thanh ghi | Độ rộng | Chương |
|---|---|---|
| Đầu ra tra embedding | 32 bit, Q.16 | [[08 - Lớp Embedding]] |
| Mã INT8 sau lượng tử hóa | 8 bit | [[06 - Lượng tử hóa]] |
| Bộ tích lũy `Linear` | 32 bit | [[07 - Lớp Linear]] |
| Đầu ra `Linear` | 32 bit, Q.16 | [[07 - Lớp Linear]] |
| Bộ tích lũy điểm attention | 20 bit | [[09 - Self-attention và softmax]] |
| Mã xác suất softmax | 8 bit | [[09 - Self-attention và softmax]] |
| Bộ tích lũy context | 22 bit | [[09 - Self-attention và softmax]] |
| Đầu ra context | 32 bit, Q.16 | [[09 - Self-attention và softmax]] |
| LayerNorm: $e$ đã thu nhỏ | 18 bit | [[10 - Lớp LayerNorm]] |
| LayerNorm: $\sum e^2$ | 48 bit | [[10 - Lớp LayerNorm]] |
| LayerNorm: đầu ra | 32 bit, Q.16 | [[10 - Lớp LayerNorm]] |
| GELU: đầu ra | 32 bit, Q.16 | [[11 - GELU và residual]] |
| Phần định trị rsqrt / nghịch đảo | 17 bit không dấu | [[13 - rsqrt và nghịch đảo]] |
| Pooling: đầu ra | 32 bit, Q.16 | [[12 - Mean pooling và cosine]] |
| Cosine: vector đã thu nhỏ / điểm | 16 bit / 17 bit (Q.15) | [[12 - Mean pooling và cosine]] |

## 14.3. Hằng số và bảng tra

| Tên | Kích thước | Định dạng |
|---|---|---|
| $R = \lceil 2^{24}/127 \rceil$ | 1 hằng số: 132 105 | chia cho 127 khi chọn scale |
| $1/\sqrt{32}$ | `Scale.const(5793, 15)` | điểm attention |
| $\log_2 e$ | 1 hằng số: 47 274 | Q.15 |
| ROM $1/m$ (lượng tử hóa) | 128 phần tử | 23 bit không dấu |
| EXP2 (softmax) | 257 phần tử | 16 bit, Q.15 |
| PHI (GELU) | 1024 phần tử | 16 bit, Q.15 |
| RSQRT | 768 phần tử | 17 bit, Q.16 |
| RECIP (nghịch đảo) | 256 phần tử | 17 bit, Q.16 |

Tất cả đều nhỏ, mỗi bảng vừa trong LUTRAM hoặc một BRAM.

## 14.4. Những gì ánh xạ tốt lên DSP48E2

Một DSP48E2 nhân $27 \times 18$ bit và tích lũy 48 bit.

| Phép toán | Độ rộng | Ghi chú |
|---|---|---|
| MAC INT8 × INT8 | acc $\le 25$ bit | Có thể gộp hai MAC INT8 vào một DSP |
| Rescale `acc · m_x m_w` | $25 \times 14$ bit → 39 bit | Vừa 1 DSP |
| `m_x · m_w` | $7 \times 7$ bit | LUT hoặc một DSP nhỏ |
| LayerNorm $e^2$, tích lũy | $18 \times 18$, 48 bit | Đúng kích thước DSP |
| LayerNorm `e·m`, `norm·G` | $18 \times 17$, $18 \times 18$ | Mỗi phép 1 DSP |
| Điểm attention, context | 20 / 22 bit | Nhỏ |

## 14.5. Những việc cần sửa trước khi viết RTL

### (1) Phép nhân rộng trong lượng tử hóa

Mỗi phần tử đầu vào của mỗi `Linear` đều tính $x \cdot \mathrm{RECIP}[m]$: $x$ 32 bit nhân 23 bit cho **khoảng 55 bit**, cần 3–4 DSP cho mỗi phần tử. Phép này chạy cho mọi phần tử (384 hoặc 1536 mỗi token), nên rất tốn kém.

**Cách sửa:** mã đầu ra chỉ có 8 bit, nên có thể dịch $x$ xuống trước khi nhân (biết $n$ thì biết có thể bỏ bao nhiêu bit thấp), để cả hai thừa số vừa một DSP. **Phải sửa mô hình NumPy trước** để giữ khớp bit với RTL.

Tương tự, $P \cdot R$ khi chọn scale cần khoảng 57 bit, nhưng mỗi token chỉ tính một lần, nên có thể làm tuần tự.

### (2) Các phép toán duyệt một hàng nhiều lần

- Lượng tử hóa theo token cần **giá trị đỉnh của cả hàng** trước khi tính được mã đầu tiên.
- Softmax cần giá trị lớn nhất và tổng của hàng.
- LayerNorm cần tổng, giá trị đỉnh và tổng bình phương.

Mỗi phép đều cần đệm cả hàng: $384 \times 32$ bit = 1.5 KB, hoặc $1536 \times 32$ bit = 6 KB cho đầu vào dense2. BRAM chứa được dễ dàng; cái giá là thêm độ trễ hoặc một pipeline hai pha.

### (3) Bộ nhớ: trọng số không vừa trên chip

| Dữ liệu | Kích thước (INT8) |
|---|---|
| Bảng word embedding | ≈ 96 MB |
| Trọng số encoder, mỗi lớp | ≈ 1.77 MB |
| Trọng số encoder, 12 lớp | ≈ 21 MB |
| Bộ nhớ on-chip XCK26 (144 BRAM36 + 64 URAM) | ≈ 2.9 MB |

Trọng số phải được **truyền luồng từ DDR4** qua AXI, theo từng lớp hoặc từng tile. Một lớp (1.77 MB) vừa trong URAM nhưng không còn chỗ cho double buffering. Việc tra embedding tốt nhất nên làm bằng phần mềm.

### (4) Bộ dịch cho từng phần tử

Lượng dịch $n_x + n_w - 16$ thay đổi theo từng kênh, nên mỗi làn đầu ra cần một **barrel shifter**. Với hàng trăm làn song song, phần này tốn một lượng LUT đáng kể. Vì $n_w$ nằm trong một khoảng hẹp, việc chuẩn hóa offline mọi kênh về một $n_w$ chung sẽ làm lượng dịch không đổi trên một hàng và gần như loại bỏ các barrel shifter. Thay đổi này cũng phải làm trong NumPy trước.

## 14.6. Ước lượng tốc độ sơ bộ

Một câu 64 token qua 12 lớp cần khoảng **2.7 tỷ MAC**. Một systolic array 1024 MAC (khoảng 512 DSP với hai MAC mỗi DSP) ở 200 MHz mất **khoảng 13 ms** tính toán. Đọc 21 MB trọng số từ DDR thêm vài ms. KV260 có 1248 DSP nên điều này khả thi, nhưng đây chỉ là ước lượng.

## 14.7. Thứ tự công việc đề xuất

1. Sửa mô hình NumPy: thu hẹp hai phép nhân rộng, và chuẩn hóa $n_w$ nếu muốn loại bỏ barrel shifter.
2. Chạy lại so sánh với PyTorch ([[15 - Kiểm chứng và độ chính xác]]) để chắc chắn độ chính xác không giảm.
3. Viết RTL từng khối, dùng mô hình NumPy làm tham chiếu cho testbench (khớp từng bit).
4. Chạy timing (setup, hold, pulse width) và utilization sau place-and-route trên `xck26-sfvc784-2LV-c` tại clock mục tiêu cho mỗi khối RTL.

---

← [[13 - rsqrt và nghịch đảo]] | Tiếp: [[15 - Kiểm chứng và độ chính xác]] →
