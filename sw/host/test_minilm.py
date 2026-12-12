"""Bit-exact test of the bare-metal MiniLM (sw/src/minilm.c, sw/src/ops.c) on the host.

Builds minilm.c natively with a software PL (sw/host/minilm_host.c), runs it on several
sentences and compares every embedding and cosine score with the NumPy golden model.

    python sw/host/test_minilm.py [--cpu]     (--cpu: GEMM by sw/src/gemm_cpu.c)
"""

import os
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from model.golden.config import MODEL_ID, MODEL_PATH  # noqa: E402
from model.golden.model import SentenceEmbeddingModel  # noqa: E402
from model.golden.utils.similarity import cosine_fixed  # noqa: E402
from sw.host import model_image  # noqa: E402

SW = ROOT / "sw"
SENTENCES = [
    "AXI hỗ trợ nhiều giao dịch outstanding như thế nào?",
    "Hợp đồng bị vô hiệu khi nào?",
    "Khi nào một hợp đồng không có hiệu lực?",
    "The systolic array computes INT8 matrix products and rescales them to Q.16.",
    "a",
]


def main():
    from transformers import AutoTokenizer

    tokenizer = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    model = SentenceEmbeddingModel(MODEL_PATH)
    tmp = Path(tempfile.mkdtemp(prefix="minilm_host_"))
    exe = tmp / "minilm_host"
    subprocess.run(
        [
            "gcc",
            "-O2",
            "-std=c11",
            "-Wall",
            "-Wextra",
            "-Werror",
            f"-I{SW}/include",
            str(SW / "host/minilm_host.c"),
            str(SW / "src/minilm.c"),
            str(SW / "src/ops.c"),
            str(SW / "src/gemm_cpu.c"),
            "-o",
            str(exe),
        ],
        check=True,
    )
    img = model_image.build(model)
    base = min(a for a, _ in img.segments)
    model_image.write_file(img, tmp / "image.bin", base)

    ids = [tokenizer(s)["input_ids"] for s in SENTENCES]
    stdin = "".join(" ".join(map(str, i)) + "\n" for i in ids)
    env = dict(os.environ, **({"GEMM_CPU": "1"} if "--cpu" in sys.argv else {}))
    out = subprocess.run(
        [str(exe), str(tmp / "image.bin"), hex(base)],
        input=stdin,
        capture_output=True,
        text=True,
        env=env,
    )
    if out.returncode:
        print(out.stderr)
        return 1

    failed, golden = 0, []
    for text, tok, line in zip(SENTENCES, ids, out.stdout.splitlines()):
        emb_text, cos_text = line.split("|")
        got = np.array(emb_text.split(), dtype=np.int64)
        ref = model(np.array([tok]))[0].astype(np.int64)
        golden.append(ref)
        cos_got = [int(v) for v in cos_text.split()]
        cos_ref = [int(cosine_fixed(ref, g)) for g in golden]
        bad = int(np.count_nonzero(got != ref)) + sum(a != b for a, b in zip(cos_got, cos_ref))
        failed += bad
        print(
            f"{len(tok):3} tokens  {'bit exact' if bad == 0 else f'{bad} values differ'}"
            f"  cosine {[round(c / 32768, 4) for c in cos_got]}  {text[:40]}"
        )
    print("\nRESULT:", "PASS" if failed == 0 else f"FAIL ({failed})")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
