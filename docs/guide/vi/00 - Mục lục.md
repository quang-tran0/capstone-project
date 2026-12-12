---
tags: [minilm, fpga, index]
---

# MiniLM chỉ dùng số nguyên trên FPGA

Bộ ghi chú này giải thích cách dự án tính **sentence embedding** và **điểm RAG** của MiniLM (`paraphrase-multilingual-MiniLM-L12-v2`) **chỉ bằng số nguyên**, đúng như phần cứng trên board KV260 sẽ làm. Mô hình NumPy trong repo (`model/golden/`) là golden model cho RTL.

Nên đọc các chương theo thứ tự, vì chương sau dựa trên các chương trước.

## Phần I — Nền tảng

1. [[01 - Tổng quan]] — bài toán, pipeline của MiniLM, vì sao dùng số nguyên
2. [[02 - Số dấu phẩy tĩnh và định dạng Q]] — biểu diễn số thực bằng số nguyên, phép dịch, làm tròn
3. [[03 - Kiểu dữ liệu phần cứng Fixed]] — lớp `Fixed` mô phỏng thanh ghi FPGA
4. [[04 - Hệ số scale m·2^-n]] — hệ số tỉ lệ dạng lũy thừa của 2, lớp `Scale`

## Phần II — Dữ liệu

5. [[05 - Lưu trữ số]] — tensor rộng Q.16 và tensor hẹp INT8, trọng số, bias
6. [[06 - Lượng tử hóa]] — chọn scale cho trọng số và activation, scale bao phủ trục nào

## Phần III — Các lớp của mô hình

7. [[07 - Lớp Linear]] — nhân ma trận INT8 và chuyển kết quả về Q.16
8. [[08 - Lớp Embedding]] — tra bảng INT8 và cộng ba vector
9. [[09 - Self-attention và softmax]] — điểm attention, softmax số nguyên, context
10. [[10 - Lớp LayerNorm]] — chuẩn hóa mà không cần phép chia hay căn bậc hai
11. [[11 - GELU và residual]] — hàm kích hoạt bằng tra bảng, phép cộng residual
12. [[12 - Mean pooling và cosine]] — mỗi câu một vector, so khớp RAG
13. [[13 - rsqrt và nghịch đảo]] — tra bảng cộng một bước Newton

## Phần IV — Tiến tới phần cứng

14. [[14 - Độ rộng bit và ánh xạ lên FPGA]] — thanh ghi, bộ nhớ, những việc cần sửa trước khi viết RTL
15. [[15 - Kiểm chứng và độ chính xác]] — so sánh với PyTorch, báo cáo, kiểm thử

## Phụ lục

- [[16 - Thuật ngữ]] — định nghĩa nhanh các thuật ngữ dùng trong bộ ghi chú

> [!info] Code tương ứng
> Repo: `capstone-project/model/`. Kiểu dữ liệu nằm trong `model/golden/hwtypes/`, các lớp nằm trong `model/golden/layers/`, các hàm số học nằm trong `model/golden/utils/`. Bản tóm tắt theo hướng code là `model/golden/README.md`. Đặc tả các module phần cứng nằm trong [[00 - Hardware Index]].
