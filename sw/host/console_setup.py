"""Prepare the KV260 question console (sw/src/console.c) over JTAG, then use it on the UART.

  1. Load the bitstream and the runner (skip with --no-load if the board still runs it).
  2. Write the model image and the tokenizer tables to DDR (skipped when already there).
  3. Split the document into chunks (sw/host/chunker.py) and write their texts.
  4. The board tokenizes and embeds every chunk (CMD_INDEX), then waits for questions.

    python sw/host/console_setup.py [document.txt] [--no-load]
    picocom -b 115200 /dev/ttyUSB1          then type a question
"""

import argparse
import struct
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from model.numpy.config import MODEL_ID, MODEL_PATH  # noqa: E402
from model.numpy.model import SentenceEmbeddingModel  # noqa: E402
from sw.host import model_image, tokenizer_image  # noqa: E402
from sw.host.chunker import chunk_file  # noqa: E402
from sw.host.tpu_jtag import Board  # noqa: E402

CMD_SYNC, CMD_INDEX = 1, 3
DB_TEXT_ADDR, DB_TEXT_MAGIC, DB_TEXT_SIZE, DB_MAX = 0x2E000000, 0x31544244, 0x00F00000, 1000
DEFAULT_DOC = Path.home() / "Downloads/ch3_EN_BK_Process.clean.txt"


def db_image(texts):
    data = [t.encode() for t in texts]
    offsets = [0]
    for d in data:
        offsets.append(offsets[-1] + len(d))
    offsets += [offsets[-1]] * (DB_MAX + 1 - len(offsets))
    blob = struct.pack(f"<4I{DB_MAX + 1}I", DB_TEXT_MAGIC, len(texts), 0, offsets[len(texts)],
                       *offsets) + b"".join(data)
    if len(texts) > DB_MAX or len(blob) > DB_TEXT_SIZE:
        raise ValueError("database too large")
    return blob


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("document", nargs="?", default=str(DEFAULT_DOC))
    parser.add_argument("--no-load", action="store_true", help="runner already loaded")
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args()

    from transformers import AutoTokenizer
    hf = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    chunks = chunk_file(args.document, hf)
    print(f"{args.document}: {len(chunks)} chunks")

    img = model_image.build(SentenceEmbeddingModel(MODEL_PATH))
    img.segments += tokenizer_image.build()

    board = Board(verbose=args.verbose)
    try:
        if not args.no_load:
            print("loading bitstream and runner over JTAG ...")
            board.load()
        mb = board.wait_ready()
        if mb["selftest"]:
            raise SystemExit("runner self-test failed:\n" + board.log())
        t0 = time.time()
        print(f"model + tokenizer image: {img.size() / 1e6:.1f} MB ...")
        wrote = model_image.upload(board, img)
        print(f"  {'written in %.0f s' % (time.time() - t0) if wrote else 'already in DDR'}")
        if board.command(CMD_SYNC)["done"] != 0:
            raise SystemExit("runner rejected the model or tokenizer description")

        board.write(DB_TEXT_ADDR, db_image([c.text for c in chunks]))
        print(f"embedding {len(chunks)} chunks on the board ...")
        t0 = time.time()
        mb = board.command(CMD_INDEX, timeout_ms=600000)
        if mb["failed"]:
            raise SystemExit(f"indexing failed, status {mb['failed']}")
        print(f"  {mb['done']} chunks indexed in {time.time() - t0:.1f} s")
    finally:
        board.close()
    print("\nThe board is ready. Open the console and type a question:\n"
          "    picocom -b 115200 /dev/ttyUSB1\n"
          "(:help for commands; exit picocom with Ctrl-A Ctrl-X)")


if __name__ == "__main__":
    main()
