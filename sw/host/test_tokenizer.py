"""Compare the bare-metal tokenizer (sw/src/tokenizer.c, built for the host) with the
HuggingFace tokenizer on a corpus: the chunks of a database file, the default passages and
edge cases (Vietnamese in NFC and NFD, full-width forms, emoji, odd spaces, code).

    python sw/host/test_tokenizer.py [--db <text file>]
"""

import argparse
import struct
import subprocess
import sys
import tempfile
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from model.golden.config import MODEL_ID  # noqa: E402
from sw.host import tokenizer_image  # noqa: E402
from sw.host.chunker import chunk_file  # noqa: E402

EXTRA = [
    "Tôi đang làm đồ án FPGA.",
    "Hợp đồng bị vô hiệu khi nào?",
    "  nhiều   khoảng\ttrắng \n ",
    "ＦＵＬＬ－ＷＩＤＴＨ ｶﾀｶﾅ ①②③ ﬁ ㎏",
    "emoji 👍🏽 👨‍👩‍👧 🇻🇳 ❤️",
    "xin chào thế giới",
    'printf("%d\\n", x); // C code -> a[i] += *p++;',
    "Ωμέγα русский 中文测试 日本語 한국어",
    "ʼ « » — – … € ™ ½",
    "",
    "a",
    "▁đã▁có▁dấu",
    "x" * 300,
    "unknown ͸͹ \U000e0001",
]


def records(texts):
    return b"".join(struct.pack("<I", len(t.encode())) + t.encode() for t in texts)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--db", default=str(ROOT / "sw/data/ch3_EN_BK_Process.clean.txt"))
    args = parser.parse_args()

    from transformers import AutoTokenizer

    hf = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    texts = list(EXTRA)
    texts += [unicodedata.normalize("NFD", t) for t in EXTRA[:3]]
    if Path(args.db).exists():
        texts += [c.text for c in chunk_file(args.db, hf)]
        texts += Path(args.db).read_text().split("\n\n")
    sys.path.insert(0, str(ROOT / "model"))
    import importlib.util

    spec = importlib.util.spec_from_file_location("model_main", ROOT / "model/main.py")
    main_mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(main_mod)
    texts += list(main_mod.DEFAULT_PASSAGES)

    tmp = Path(tempfile.mkdtemp(prefix="tok_host_"))
    exe = tmp / "tok_host"
    subprocess.run(
        [
            "gcc",
            "-O2",
            "-std=c11",
            "-Wall",
            "-Wextra",
            "-Werror",
            f"-I{ROOT}/sw/include",
            str(ROOT / "sw/host/tok_host.c"),
            str(ROOT / "sw/src/tokenizer.c"),
            "-o",
            str(exe),
        ],
        check=True,
    )
    segments = tokenizer_image.build()
    base = min(a for a, _ in segments)
    end = max(a + len(d) for a, d in segments)
    img = bytearray(end - base)
    for a, d in segments:
        img[a - base : a - base + len(d)] = d
    (tmp / "tok.bin").write_bytes(img)

    out = subprocess.run(
        [str(exe), str(tmp / "tok.bin"), hex(base)],
        input=records(texts),
        capture_output=True,
        check=True,
    )
    lines = out.stdout.decode().splitlines()
    bad = 0
    for text, line in zip(texts, lines):
        got = [int(v) for v in line.split()]
        ref = hf(text)["input_ids"]
        if got != ref:
            bad += 1
            if bad <= 10:
                print(f"MISMATCH {text[:60]!r}\n  C : {got[:20]}\n  HF: {ref[:20]}")
    print(f"{len(texts)} texts, {len(texts) - bad} identical, {bad} differ")
    print("RESULT:", "PASS" if bad == 0 else "FAIL")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
