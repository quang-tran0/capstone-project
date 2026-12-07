---
tags: [minilm, fpga, glossary]
---

# Phụ lục — Thuật ngữ

← [[15 - Kiểm chứng và độ chính xác]] | Về: [[00 - Mục lục]]

| Thuật ngữ | Ý nghĩa | Xem |
|---|---|---|
| **Accumulator** (bộ tích lũy) | Thanh ghi cộng dồn kết quả của nhiều phép nhân | [[07 - Lớp Linear]] |
| **Barrel shifter** | Bộ dịch có lượng dịch thay đổi được lúc chạy | [[14 - Độ rộng bit và ánh xạ lên FPGA]] |
| **BRAM / URAM** | Các khối bộ nhớ on-chip của FPGA (mỗi khối 36 Kb / 288 Kb) | [[14 - Độ rộng bit và ánh xạ lên FPGA]] |
| **Code** (mã) | Số nguyên được lưu thay cho giá trị thực sau lượng tử hóa | [[06 - Lượng tử hóa]] |
| **Cosine similarity** (độ tương đồng cosine) | Độ tương đồng của hai vector, trong $[-1, 1]$ | [[12 - Mean pooling và cosine]] |
| **DSP48E2** | Khối của FPGA Xilinx: nhân $27 \times 18$ bit + tích lũy 48 bit | [[14 - Độ rộng bit và ánh xạ lên FPGA]] |
| **Fixed-point** (dấu phẩy tĩnh) | Số thực được biểu diễn bằng số nguyên với dấu phẩy nhị phân cố định | [[02 - Số dấu phẩy tĩnh và định dạng Q]] |
| **Golden model** | Mô hình tham chiếu mà RTL phải tái tạo đúng kết quả | [[01 - Tổng quan]] |
| **LSB** | Bit có trọng số thấp nhất; 1 LSB của Q.16 là $2^{-16}$ | [[02 - Số dấu phẩy tĩnh và định dạng Q]] |
| **LUT / ROM** | Bảng các giá trị tính trước | [[11 - GELU và residual]] |
| **MAC** | Nhân-tích lũy (multiply-accumulate) | [[07 - Lớp Linear]] |
| **Mask** | Đánh dấu token thật (1) và token padding (0) | [[09 - Self-attention và softmax]] |
| **Newton's method** (phương pháp Newton) | Tinh chỉnh lặp; mỗi bước nhân đôi số bit đúng | [[13 - rsqrt và nghịch đảo]] |
| **Offline** | Khâu chuẩn bị trên PC, được phép dùng float | [[01 - Tổng quan]] |
| **Outlier** (ngoại lai) | Kênh có giá trị lớn hơn nhiều so với các kênh khác | [[06 - Lượng tử hóa]] |
| **Overflow** (tràn số) | Giá trị vượt độ rộng thanh ghi và các bit cao bị mất | [[02 - Số dấu phẩy tĩnh và định dạng Q]] |
| **Peak** (giá trị đỉnh) | Giá trị tuyệt đối lớn nhất của một hàng hoặc cột | [[06 - Lượng tử hóa]] |
| **Priority encoder** (bộ mã hóa ưu tiên) | Mạch tìm bit 1 cao nhất (`leading_one`) | [[13 - rsqrt và nghịch đảo]] |
| **Q.$f$** | Số nguyên biểu diễn giá trị $X \cdot 2^{-f}$ | [[02 - Số dấu phẩy tĩnh và định dạng Q]] |
| **Quantization** (lượng tử hóa) | Chuyển giá trị thực thành các mã nguyên kèm scale | [[06 - Lượng tử hóa]] |
| **RAG** | Retrieval-Augmented Generation: truy xuất tài liệu liên quan để trả lời | [[01 - Tổng quan]] |
| **Register** (thanh ghi) | Phần tử lưu trữ có độ rộng bit cố định; là `resize` trong mô hình | [[03 - Kiểu dữ liệu phần cứng Fixed]] |
| **Rescale** | Nhân với $m$ và dịch theo $n$ để đưa kết quả về Q.16 | [[04 - Hệ số scale m·2^-n]] |
| **Residual** | Cộng đầu vào của một khối vào đầu ra của nó | [[11 - GELU và residual]] |
| **round_shift** | Dịch phải có làm tròn nửa lên | [[02 - Số dấu phẩy tĩnh và định dạng Q]] |
| **RTL** | Mô tả phần cứng bằng Verilog/SystemVerilog | [[14 - Độ rộng bit và ánh xạ lên FPGA]] |
| **Saturate** (bão hòa) | Kẹp về khoảng cho phép thay vì để tràn | [[03 - Kiểu dữ liệu phần cứng Fixed]] |
| **Scale** | Hệ số $m \cdot 2^{-n}$ gắn với các mã nguyên | [[04 - Hệ số scale m·2^-n]] |
| **Sentence embedding** | Vector 384 chiều biểu diễn nghĩa của một câu | [[12 - Mean pooling và cosine]] |
| **Systolic array** | Lưới các ô nhân-tích lũy dùng cho phép nhân ma trận | [[07 - Lớp Linear]] |
| **Token** | Mảnh văn bản do tokenizer tạo ra (một từ hoặc một phần của từ) | [[08 - Lớp Embedding]] |
| **Wide / narrow tensor** (tensor rộng / hẹp) | Q.16 32 bit / INT8 + scale | [[05 - Lưu trữ số]] |

---

← [[15 - Kiểm chứng và độ chính xác]] | Về: [[00 - Mục lục]]
