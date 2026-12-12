# Phần mềm bare-metal cho KV260

Runner chạy trên A53 #0, không cần thẻ SD: nạp qua JTAG, phi tuyến của MiniLM chạy trên PS,
mọi phép nhân ma trận chạy trên PL (`tpu_top`).

## Hỏi đáp trên console UART

Cần: board cắm nguồn 12 V và cáp micro-USB vào cổng J4; laptop đã có bitstream
(`hw/bd/out/tpu_system.xsa`, dựng bằng `hw/bd/build_system.tcl`) và runner (`make -C sw`).

1. Nạp board và cơ sở dữ liệu (mỗi lần bật nguồn board):

   ```bash
   model/.venv/bin/python sw/host/console_setup.py ~/Downloads/ch3_EN_BK_Process.clean.txt
   ```

   Script nạp bitstream và runner, ghi model + tokenizer (126 MB, khoảng 3 phút, bỏ qua nếu
   DDR vẫn còn), cắt tài liệu thành chunk ≤ 128 token, rồi board tự tách token và tính
   embedding cho từng chunk. Board vẫn chạy thì thêm `--no-load` để chỉ nạp lại tài liệu.

2. Mở console:

   ```bash
   picocom -b 115200 /dev/ttyUSB1
   ```

   Gõ câu hỏi (tiếng Anh hoặc tiếng Việt) rồi Enter. Board in 3 chunk gần nhất cùng cosine
   và thời gian từng bước. Lệnh: `:help`, `:list`, `:show N`, `:top K`, `:time`,
   `:tok TEXT`, `:add TEXT`, `:index`. Thoát picocom: Ctrl-A rồi Ctrl-X.

Chỉ một chương trình được mở `/dev/ttyUSB1` cùng lúc; hai chương trình cùng đọc sẽ chia nhau
các ký tự.

## Công cụ khác

| Lệnh | Việc |
|---|---|
| `make -C sw run` | nạp bitstream và runner, self-test GEMM in ra UART |
| `python sw/host/rag_demo.py --check` | nhúng 10 đoạn mẫu và một câu hỏi, đo thời gian, so bit-exact với NumPy |
| `python sw/host/check_model.py` | chạy mọi GEMM của một câu trên PL, so bit-exact |
| `python sw/host/test_minilm.py` | chạy `minilm.c` trên laptop (PL giả lập), so bit-exact với NumPy |
| `python sw/host/test_tokenizer.py` | so tokenizer C với HuggingFace |

## Tổ chức bộ nhớ DDR

| Địa chỉ | Nội dung |
|---|---|
| `0x1000_0000` | runner (code, stack) |
| `0x1080_0000` | mailbox, lệnh, kết quả, log UART (không cache, laptop đọc qua JTAG) |
| `0x1F00_0000` | mô tả model, header ảnh, mô tả tokenizer |
| `0x2000_0000` | trọng số (COL packet, DMA đọc) |
| `0x2200_0000` | bảng embedding |
| `0x2800_0000` | LayerNorm, LUT |
| `0x2C00_0000` | tokenizer |
| `0x2E00_0000` | văn bản các chunk |
| `0x2F00_0000` | embedding các chunk |
| `0x3000_0000` | vùng làm việc của `minilm.c` |
