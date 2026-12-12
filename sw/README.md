# Bare-metal software for the KV260

The runner runs on A53 #0 and needs no SD card: it is loaded over JTAG, the non-linear parts of
MiniLM run on the PS, and every matrix product runs on the PL (`tpu_top`).

## Questions and answers on the UART console

Needed: the board on its 12 V supply with the micro-USB cable in port J4; on the laptop, the
bitstream (`hw/bd/out/tpu_system.xsa`, built with `hw/bd/build_system.tcl`) and the runner
(`make -C sw`).

1. Load the board and the database (at every power-on of the board):

   ```bash
   model/.venv/bin/python sw/host/console_setup.py sw/data/ch3_EN_BK_Process.clean.txt
   ```

   The script loads the bitstream and the runner, writes the model + tokenizer (126 MB, about
   3 minutes, skipped if DDR still holds them), cuts the document into chunks of ≤ 128 tokens,
   then the board tokenizes and computes the embedding of each chunk by itself. If the board is
   still running, add `--no-load` to reload only the document.

2. Open the console:

   ```bash
   picocom -b 115200 /dev/ttyUSB1
   ```

   Type a question (in English or Vietnamese) and press Enter. The board prints the 3 nearest
   chunks with their cosine and the time of each step. Commands: `:help`, `:list`, `:show N`,
   `:top K`, `:time`, `:tok TEXT`, `:add TEXT`, `:index`. To quit picocom: Ctrl-A then Ctrl-X.

Only one program may have `/dev/ttyUSB1` open at a time; two programs reading it split the
characters between them.

## Other tools

| Command | What it does |
|---|---|
| `make -C sw run` | load the bitstream and the runner, GEMM self-test printed on the UART |
| `python sw/host/rag_demo.py --check` | embed 10 sample passages and one question, measure the time, compare bit-exact with NumPy |
| `python sw/host/check_model.py` | run every GEMM of one sentence on the PL, compare bit-exact |
| `python sw/host/test_minilm.py` | run `minilm.c` on the laptop (PL emulated), compare bit-exact with NumPy |
| `python sw/host/test_tokenizer.py` | compare the C tokenizer with HuggingFace |

## DDR memory map

| Address | Content |
|---|---|
| `0x1000_0000` | runner (code, stack) |
| `0x1080_0000` | mailbox, commands, results, UART log (uncached, read by the laptop over JTAG) |
| `0x1F00_0000` | model description, image header, tokenizer description |
| `0x2000_0000` | weights (COL packets, read by the DMA) |
| `0x2200_0000` | embedding tables |
| `0x2800_0000` | LayerNorm, LUTs |
| `0x2C00_0000` | tokenizer |
| `0x2E00_0000` | chunk texts |
| `0x2F00_0000` | chunk embeddings |
| `0x3000_0000` | workspace of `minilm.c` |
