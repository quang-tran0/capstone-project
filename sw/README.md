# Phần mềm bare-metal cho KV260

Runner chạy trên A53 #0, không cần thẻ SD: nạp qua JTAG, phi tuyến của MiniLM chạy trên PS,
mọi phép nhân ma trận chạy trên PL (`tpu_top`).

## Hỏi đáp trên console UART

Cần: board cắm nguồn 12 V và cáp micro-USB vào cổng J4; laptop đã có bitstream
(`hw/bd/out/tpu_system.xsa`, dựng bằng `hw/bd/build_system.tcl`) và runner (`make -C sw`).

1. Nạp board và cơ sở dữ liệu (mỗi lần bật nguồn board):

   ```bash
   model/.venv/bin/python sw/host/console_setup.py sw/data/ch3_EN_BK_Process.clean.txt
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
| `TPU_XSA=$PWD/hw/bd/out_ops/tpu_system.xsa make -C sw run` | như trên với bitstream có Operator Engine (`VERSION` 0x0002_0000): thêm self-test quantize, LayerNorm, softmax, GELU trên PL so bit-exact với `ops.c` (`src/op_job.c`) |
| `python sw/host/rag_demo.py --check` | nhúng 10 đoạn mẫu và một câu hỏi, đo thời gian, so bit-exact với NumPy |
| `python sw/host/check_model.py` | chạy mọi GEMM của một câu trên PL, so bit-exact |
| `python sw/host/test_minilm.py` | chạy `minilm.c` trên laptop (PL giả lập), so bit-exact với NumPy |
| `python sw/host/test_tokenizer.py` | so tokenizer C với HuggingFace |

## Operator Engine (giai đoạn 2)

Bitstream có Operator Engine dựng bằng
`vivado -mode batch -source hw/bd/build_system.tcl -tclargs 200 8 ops` (trong `hw/bd/`), ra
`hw/bd/out_ops/tpu_system.xsa` (không track trong git, dựng lại nếu thiếu). Biến môi trường
`TPU_XSA` chọn bitstream này cho `make -C sw run` và các script trong `sw/host/` (qua
`tpu_load` của `scripts/run_jtag.tcl`). Khi `VERSION` ≥ 0x0002_0000, runner chạy thêm
`op_selftest()` lúc khởi động và ghi kết quả vào `mailbox.op_selftest` (0x40). Runner chưa
dùng engine trong `minilm.c`: mọi phép phi tuyến của câu vẫn chạy trên PS.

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
