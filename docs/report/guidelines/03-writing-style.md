# 03. Văn phong

Report viết theo **giọng báo cáo khoa học**: kể lại vấn đề, cách giải quyết và kết quả cho người
đọc chưa biết dự án (hội đồng, giảng viên phản biện). Không viết theo giọng ghi chú kỹ thuật hay
spec nội bộ (`docs/hw/`).

## Ngôn ngữ

- Tiếng Anh, chính tả **Mỹ**: *behavior, color, optimize, modeling, center, analyze*. Không dùng
  *behaviour, colour, optimise, modelling, centre*.
- Câu đầy đủ, thì hiện tại cho thiết kế ("The array computes..."), thì quá khứ cho việc đã làm và
  đã đo ("The design was placed and routed at 200 MHz").
- Ngôi thứ nhất số nhiều ("we") chỉ khi nói về quyết định của nhóm. Còn lại ưu tiên chủ ngữ là
  thiết kế hoặc module.
- Không dùng đại từ giới tính cho người thật. Viết vòng để tránh đại từ.
- Cảnh báo ngữ pháp kiểu LTeX về thuật ngữ kỹ thuật thường là báo nhầm. Không sửa thuật ngữ đúng
  chỉ để hết cảnh báo.

## Cấu trúc đoạn và chương

- Mỗi chương mở bằng một đoạn giới thiệu: chương giải quyết câu hỏi gì, gồm những phần nào. Không
  để `\chapter` đứng liền `\section`.
- Mỗi section mở bằng ít nhất một câu dẫn trước khi vào bảng, hình hay danh sách.
- Mỗi bảng và hình có **câu dẫn trong thân bài** nhắc tới nó bằng `\cref{...}`, đặt trước float,
  nói người đọc cần thấy gì ở đó. Không chèn float "trơ trọi".
- Section về một block phần cứng đi theo trình tự: **Problem → Position in the Design →
  Interface → Operation → Functional Requirements → Implementation Results**. Trong report có thể
  gộp hoặc rút gọn (xem `04-structure.md`), nhưng giữ thứ tự lập luận đó.
- Kết thúc chương dài bằng một đoạn tóm tắt ngắn hoặc câu chuyển sang chương sau.
- Danh sách gạch đầu dòng chỉ dùng cho những thứ thật sự liệt kê được (tính năng, giả định). Lập
  luận thì viết thành đoạn văn.

## Những thứ không được viết

- Ghi chú bảo trì hoặc lời nhắn cho người sửa sau ("TODO update this", "see the RTL for details",
  "this section will be expanded"). Dùng `\todo{}` cho việc còn thiếu.
- Đoạn văn mẫu lặp lại ở nhiều chỗ. Một câu chung (ví dụ "timing is post-route, not a test on the
  board") chỉ nói **một lần** ở chỗ hợp lý nhất rồi dẫn lại.
- Đánh giá chủ quan không có số liệu ("very fast", "highly efficient"). Thay bằng con số kèm nguồn.
- Viết tắt chưa khai báo. Mọi từ viết tắt dùng `\ac{...}` (xem `05-latex.md`).

## Thuật ngữ thống nhất

Dùng đúng một cách gọi trong toàn report:

| Dùng | Không dùng |
| --- | --- |
| systolic array (16×16, output-stationary) | systolic matrix, PE grid |
| processing element (PE) | cell, MAC unit (khi nói về PE) |
| GEMM job | task, operation (khi nói về một lần chạy GEMM) |
| programmable logic (PL), processing system (PS) | FPGA side, ARM side (trong văn chính thức) |
| golden model | reference model, software model (khi nói về `model/numpy/`) |
| scale $m \cdot 2^{-n}$ | scaling factor không rõ dạng |
| Q.16 | Q16.16, fixed-point 16 (khi nói về tensor rộng) |
| per-token / per-channel scale | dynamic scale chung chung |
| post-route timing | timing (không nói rõ giai đoạn) |

Tên module, tín hiệu, tham số luôn dùng macro (`\module{}`, `\sig{}`, `\param{}`), không viết chữ
thường.

## Số liệu trong văn bản

- Có đơn vị, cách bằng khoảng trắng hẹp: `200\,MHz`, `0.490\,ns`. Hoặc dùng `siunitx` nếu đã nạp.
- Phân cách hàng nghìn bằng dấu phẩy: 14,011 LUT.
- Tỷ lệ tài nguyên ghi kèm số tuyệt đối: "14,011 LUTs (12.0%)".
