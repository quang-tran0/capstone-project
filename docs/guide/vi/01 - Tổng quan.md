---
tags: [minilm, fpga, overview]
---

# Chương 1 — Tổng quan

← [[00 - Mục lục]] | Tiếp: [[02 - Số dấu phẩy tĩnh và định dạng Q]] →

## 1.1. Bài toán

Dự án xây dựng một hệ thống RAG (Retrieval-Augmented Generation) có giai đoạn tìm kiếm chạy trên FPGA. Mỗi câu được biến thành một **vector 384 chiều** (sentence embedding). Hai câu càng gần nhau về nghĩa thì cosine giữa hai vector càng gần 1. Khi người dùng đặt câu hỏi, hệ thống tính embedding của câu hỏi rồi so sánh với embedding của các đoạn tài liệu để lấy ra những đoạn liên quan nhất.

Mô hình được dùng là **MiniLM** (`paraphrase-multilingual-MiniLM-L12-v2`), một transformer nhỏ:

| Tham số | Giá trị |
|---|---|
| Số lớp encoder | 12 |
| Kích thước ẩn $N$ | 384 |
| Số head attention $H$ | 12, mỗi head $D = 32$ chiều |
| Kích thước trung gian của FFN $F$ | 1536 |
| Từ vựng | 250 037 token |
| Số token tối đa mỗi câu | 512 (dự án dùng tối đa 128) |

## 1.2. Pipeline của MiniLM

```mermaid
flowchart TD
    T[Câu] --> TOK[Tokenizer: tách thành các token ID]
    TOK --> EMB[Embedding: từ + vị trí + loại token → LayerNorm]
    EMB --> ENC
    subgraph ENC [Lớp encoder × 12]
        direction TB
        A[Self-attention] --> AO[Dense + residual → LayerNorm]
        AO --> F1[Dense 384→1536 → GELU]
        F1 --> F2[Dense 1536→384 + residual → LayerNorm]
    end
    ENC --> P[Mean pooling: lấy trung bình theo token → vector 384 chiều]
    P --> C[Cosine với các vector tài liệu → điểm RAG]
```

Tokenizer chạy bằng phần mềm (CPU ARM của KV260). Toàn bộ phần từ embedding đến cosine là phần cần tăng tốc.

## 1.3. Vì sao dùng số nguyên

Mô hình gốc dùng số dấu phẩy động 32 bit (float32). Trên FPGA, dấu phẩy động rất tốn kém: một bộ cộng hoặc bộ nhân float chiếm nhiều LUT và DSP, lại chạy chậm hơn, còn các phép như `exp`, `sqrt` và phép chia thì tốn hơn nữa. Trong khi đó, khối DSP48E2 của FPGA Xilinx thực hiện **phép nhân số nguyên 27 × 18 bit và phép tích lũy 48 bit** chỉ trong một chu kỳ.

Vì vậy dự án chuyển toàn bộ phép tính sang số nguyên:

- **Lúc chạy chỉ dùng:** cộng, trừ, nhân số nguyên, dịch bit, so sánh, tra bảng (LUT/ROM).
- **Không bao giờ dùng:** phép chia, căn bậc hai, `exp`, `erf`, dấu phẩy động.

## 1.4. Offline và lúc chạy

Mỗi phép toán "khó" được tách thành hai phần:

| Phần | Ở đâu | Được phép dùng |
|---|---|---|
| **Offline** (chuẩn bị) | PC, một lần | Mọi thứ, kể cả float: lượng tử hóa trọng số, hằng số, bảng tra |
| **Lúc chạy** (run time) | FPGA, mỗi câu | Chỉ phép toán số nguyên |

Ví dụ: GELU cần `erf`. Offline, ta tính trước một bảng $\Phi(x)$ có 1024 phần tử. Lúc chạy, FPGA chỉ cần tra bảng rồi nhân.

## 1.5. Golden model

Trước khi viết RTL, dự án viết một **mô hình NumPy** thực hiện chính xác các phép toán số nguyên mà phần cứng sẽ làm. Mô hình này có ba mục đích:

1. **Đo độ chính xác** so với PyTorch float32 trước khi bỏ công làm phần cứng.
2. **Chốt độ rộng bit** của từng thanh ghi: mô hình báo lỗi ngay khi một giá trị không vừa.
3. **Cung cấp kết quả mong đợi cho testbench RTL**: RTL phải khớp mô hình NumPy **đến từng bit**.

Để mô hình NumPy bám sát phần cứng, mỗi số là một kiểu dữ liệu có độ rộng bit cố định, được mô tả trong [[03 - Kiểu dữ liệu phần cứng Fixed]] và [[04 - Hệ số scale m·2^-n]].

## 1.6. Tóm tắt kết quả

So với PyTorch float32 (chi tiết trong [[15 - Kiểm chứng và độ chính xác]]):

| Đại lượng | Kết quả |
|---|---|
| Cosine giữa embedding của NumPy và PyTorch | 0.9985 – 0.9997 |
| Sai số điểm RAG lớn nhất | 0.012 |
| Top 3 kết quả tìm kiếm | Giống hệt PyTorch |

---

← [[00 - Mục lục]] | Tiếp: [[02 - Số dấu phẩy tĩnh và định dạng Q]] →
