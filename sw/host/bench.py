"""Latency of one sentence embedding: KV260 (PS + PL, PS only) against the laptop CPU.

Same sentences, same token ids, tokenizer excluded everywhere:
  board PS+PL     bare-metal C on one A53 (1333 MHz), GEMM jobs on the PL (200 MHz)
  board PS only   the same C, GEMM jobs on the A53 too (NEON, sw/src/gemm_cpu.c)
  laptop          PyTorch FP32 (model/float_ref), PyTorch INT8 (dynamic quantization of every
                  Linear), ONNX Runtime INT8 (MODEL_INT8_PATH, model/golden/config.py); 1 thread and
                  all threads
Board times come from the PS timer (no JTAG); laptop times are the median of `--runs` runs.
Every embedding is compared with PyTorch FP32 (cosine); the board ones also bit for bit with
the NumPy golden model.

    python sw/host/bench.py [--no-load] [--runs 20] [--json out.json]
"""

import argparse
import json
import statistics
import struct
import sys
import time
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from model.golden.config import MODEL_ID, MODEL_INT8_PATH, MODEL_PATH  # noqa: E402
from model.golden.model import SentenceEmbeddingModel  # noqa: E402
from sw.host import model_image, tokenizer_image  # noqa: E402
from sw.host.chunker import chunk_file  # noqa: E402
from sw.host.tpu_jtag import Board  # noqa: E402

CMD_SYNC, CMD_EMBED = 1, 2
CMD_ADDR, RESULT_ADDR = 0x10900000, 0x10910000
RESULT_HEAD = "<4I16Q12Q6Q6Q6Q"
HIDDEN = 384
DOC = ROOT / "sw/data/ch3_EN_BK_Process.clean.txt"


def sentences(tok):
    """Texts of about 8, 16, 32, 64, 100 and 128 tokens."""
    chunks = [c.text for c in chunk_file(DOC, tok)]
    fixed = [
        "What is a zombie process?",
        "How do two processes communicate with each other through an ordinary pipe?",
        "When a parent process creates a child process with fork() and the child later "
        "terminates, what exactly happens to the child if the parent never calls wait() or "
        "waitpid() to collect its exit status, what is such a process called, and what happens "
        "to a child process that keeps running after its parent has already terminated, "
        "including how operating systems such as Linux handle these processes through "
        "cascading termination or by assigning them a new parent?",
    ]

    def n(t):
        return len(tok(t)["input_ids"])

    def closest(target):
        return min(chunks, key=lambda c: (abs(n(c) - target), c))

    texts = fixed[:2] + [closest(32), closest(64), fixed[2], closest(128)]
    return sorted(texts, key=n)


def board_embed(board, ids, cpu):
    cmd = struct.pack(f"<4I{len(ids)}I", len(ids), 0, 0, cpu, *ids)
    board.write(CMD_ADDR, cmd)
    mb = board.command(CMD_EMBED, timeout_ms=120000)
    head_len = struct.calcsize(RESULT_HEAD)
    raw = board.read(RESULT_ADDR, head_len + 4 * HIDDEN)
    head = struct.unpack(RESULT_HEAD, raw[:head_len])
    if mb["failed"] or head[0]:
        raise RuntimeError(f"board embed failed: {head[0]}")
    hz, t = head[3], head[4:20]
    emb = np.frombuffer(raw[head_len:], dtype="<i4").astype(np.int64)
    gemm = t[8] + t[9]  # GEMM + cache maintenance
    return dict(
        total=1e3 * t[0] / hz,
        gemm=1e3 * gemm / hz,
        ps=1e3 * (t[0] - gemm) / hz,
        pl_cycles=sum(head[32:38]),
        emb=emb,
    )


def timed(fn, runs):
    for _ in range(3):
        fn()
    samples = []
    for _ in range(runs):
        t0 = time.perf_counter()
        fn()
        samples.append(time.perf_counter() - t0)
    return 1e3 * statistics.median(samples)


def cos(a, b):
    a, b = np.asarray(a, np.float64).ravel(), np.asarray(b, np.float64).ravel()
    return float(a @ b / np.linalg.norm(a) / np.linalg.norm(b))


def laptop(texts_ids, runs):
    import onnxruntime as ort
    import torch

    sys.path.insert(0, str(ROOT / "model/float_ref"))
    from main import SentenceEmbeddingModel as TorchModel
    from main import load_model_from_onnx

    fp32 = TorchModel(load_model_from_onnx(MODEL_PATH)).eval()
    int8 = torch.ao.quantization.quantize_dynamic(fp32, {torch.nn.Linear}, dtype=torch.qint8)

    def ort_session(threads):
        so = ort.SessionOptions()
        so.intra_op_num_threads = threads
        so.inter_op_num_threads = 1
        return ort.InferenceSession(str(MODEL_INT8_PATH), so, providers=["CPUExecutionProvider"])

    all_threads = torch.get_num_threads()
    results = {}
    for threads in (1, all_threads):
        torch.set_num_threads(threads)
        sess = ort_session(threads)
        for ids in texts_ids:
            x = torch.tensor([ids])
            mask = torch.ones_like(x)
            with torch.inference_mode():
                e32 = fp32(x, attention_mask=mask)[0].numpy()
                e8 = int8(x, attention_mask=mask)[0].numpy()
                t32 = timed(lambda: fp32(x, attention_mask=mask), runs)
                t8 = timed(lambda: int8(x, attention_mask=mask), runs)
            feeds = {
                "input_ids": np.array([ids], np.int64),
                "attention_mask": np.ones((1, len(ids)), np.int64),
                "token_type_ids": np.zeros((1, len(ids)), np.int64),
            }
            hidden = sess.run(None, feeds)[0]
            eo = hidden[0].mean(axis=0)
            to = timed(lambda: sess.run(None, feeds), runs)
            key = (len(ids), threads)
            results[key] = dict(
                torch_fp32=t32, torch_int8=t8, ort_int8=to, emb_fp32=e32, emb_int8=e8, emb_ort=eo
            )
    return results, all_threads


def setup(threads, runs):
    """Conditions of the measurement, stored with the results."""
    import platform

    import onnxruntime
    import torch

    cpu = platform.processor()
    if Path("/proc/cpuinfo").exists():
        cpu = next(
            (
                line.split(":", 1)[1].strip()
                for line in Path("/proc/cpuinfo").read_text().splitlines()
                if line.startswith("model name")
            ),
            cpu,
        )
    elif platform.system() == "Windows":  # platform.processor() is only the family
        import winreg

        key = winreg.OpenKey(
            winreg.HKEY_LOCAL_MACHINE, r"HARDWARE\DESCRIPTION\System\CentralProcessor\0"
        )
        cpu = winreg.QueryValueEx(key, "ProcessorNameString")[0].strip()
    return dict(
        date=time.strftime("%Y-%m-%d %H:%M"),
        laptop_cpu=cpu,
        laptop_threads=threads,
        torch=torch.__version__,
        onnxruntime=onnxruntime.__version__,
        board="KV260, bare-metal runner on one Cortex-A53 at 1333 MHz, PL at 200 MHz",
        board_timer="PS generic timer, 99.999 MHz",
        tokenizer="excluded everywhere",
        laptop_runs=runs,
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--no-load", action="store_true", help="runner already loaded")
    parser.add_argument("--runs", type=int, default=20)
    parser.add_argument("--json", help="write the measurements here")
    parser.add_argument("--skip-board", action="store_true")
    args = parser.parse_args()

    from transformers import AutoTokenizer

    tok = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    texts = sentences(tok)
    ids = [tok(t)["input_ids"] for t in texts]
    golden_model = SentenceEmbeddingModel(MODEL_PATH)
    golden = [golden_model(np.array([i]))[0].astype(np.int64) for i in ids]

    board_res = {}
    if not args.skip_board:
        img = model_image.build(golden_model)
        img.segments += tokenizer_image.build()
        board = Board()
        try:
            if not args.no_load:
                print("loading bitstream and runner over JTAG ...")
                board.load()
            board.wait_ready()
            if model_image.ensure(board, img) != 0:
                raise SystemExit("runner rejected the model")
            for i, g in zip(ids, golden):
                for cpu in (0, 1):
                    r = board_embed(board, i, cpu)
                    r["bit_exact"] = bool(np.array_equal(r["emb"], g))
                    board_res[(len(i), cpu)] = r
                print(
                    f"  board: {len(i):3} tokens  PS+PL {board_res[(len(i), 0)]['total']:8.2f} ms"
                    f"   PS only {board_res[(len(i), 1)]['total']:8.2f} ms"
                )
        finally:
            board.close()

    print("laptop runs ...")
    lap, all_threads = laptop(ids, args.runs)

    print(f"\nlatency per sentence (ms), tokenizer excluded; laptop median of {args.runs}")
    head = (
        f"{'tokens':>6} | {'KV260 PS+PL':>11} {'KV260 ARM':>10} | "
        f"{'FP32 1T':>8} {'INT8 1T':>8} {'ORT8 1T':>8} | "
        f"{'FP32 ' + str(all_threads) + 'T':>8} {'INT8 ' + str(all_threads) + 'T':>8} "
        f"{'ORT8 ' + str(all_threads) + 'T':>8}"
    )
    print(head)
    print("-" * len(head))
    rows = []
    for i, g in zip(ids, golden):
        n = len(i)
        b0, b1 = board_res.get((n, 0)), board_res.get((n, 1))
        l1, la = lap[(n, 1)], lap[(n, all_threads)]
        print(
            f"{n:6} | {b0['total'] if b0 else float('nan'):11.2f} "
            f"{b1['total'] if b1 else float('nan'):10.2f} | {l1['torch_fp32']:8.2f} "
            f"{l1['torch_int8']:8.2f} {l1['ort_int8']:8.2f} | {la['torch_fp32']:8.2f} "
            f"{la['torch_int8']:8.2f} {la['ort_int8']:8.2f}"
        )
        ours = b0["emb"] if b0 else g
        accuracy = dict(
            cos_board=cos(ours, l1["emb_fp32"]),
            cos_torch_int8=cos(l1["emb_int8"], l1["emb_fp32"]),
            cos_ort_int8=cos(l1["emb_ort"], l1["emb_fp32"]),
        )
        rows.append(
            dict(
                tokens=n,
                accuracy_vs_fp32=accuracy,
                board_pspl=b0 and {k: v for k, v in b0.items() if k != "emb"},
                board_arm=b1 and {k: v for k, v in b1.items() if k != "emb"},
                laptop_1t={k: v for k, v in l1.items() if not k.startswith("emb")},
                laptop_all={k: v for k, v in la.items() if not k.startswith("emb")},
            )
        )

    print("\nsplit of the board time (ms): PS work / GEMM")
    for i in ids:
        n = len(i)
        if (n, 0) in board_res:
            b0, b1 = board_res[(n, 0)], board_res[(n, 1)]
            print(
                f"{n:6} tokens  PS+PL: PS {b0['ps']:7.2f} + PL {b0['gemm']:7.2f}"
                f"   | ARM only: PS {b1['ps']:7.2f} + A53 GEMM {b1['gemm']:8.2f}"
                f"   | GEMM speed-up x{b1['gemm'] / b0['gemm']:.1f}"
            )

    print("\naccuracy: cosine with PyTorch FP32 (1 = same direction)")
    for i, g in zip(ids, golden):
        n = len(i)
        lp = lap[(n, 1)]
        ours = board_res[(n, 0)]["emb"] if (n, 0) in board_res else g
        exact = all(board_res[(n, c)]["bit_exact"] for c in (0, 1)) if (n, 0) in board_res else None
        print(
            f"{n:6} tokens  KV260 {cos(ours, lp['emb_fp32']):.5f}"
            f"{' (bit exact with NumPy, both modes)' if exact else ''}   "
            f"PyTorch INT8 {cos(lp['emb_int8'], lp['emb_fp32']):.5f}   "
            f"ORT INT8 {cos(lp['emb_ort'], lp['emb_fp32']):.5f}"
        )
    if args.json:
        Path(args.json).write_text(
            json.dumps(
                dict(
                    setup=setup(all_threads, args.runs),
                    texts=texts,
                    threads=all_threads,
                    rows=rows,
                ),
                indent=1,
            )
        )


if __name__ == "__main__":
    main()
