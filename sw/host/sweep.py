"""Measurement sweeps for charts and the paper: KV260 board, host CPU and host GPU.

    python sw/host/sweep.py <stage> <output folder>

    tokens   board: latency vs sequence length, PS+PL and ARM only
    arm      board: ARM-only latency vs length (whole-sentence speed-up)
    repeat   board: repeatability (100 runs at 128 tokens) and SYSMON temperatures/voltages
    gemm     board: synthetic GEMM jobs, cycles vs M/K/N/batch
    grid     board: denser GEMM grid, efficiency vs K and N
    laptop   host CPU: PyTorch FP32/INT8 and ONNX Runtime INT8, latency vs length and threads,
             batched throughput
    gpu      host GPU (CUDA): PyTorch FP32/FP16 and ONNX Runtime CUDA, latency, throughput
             and power (needs a CUDA build of PyTorch and onnxruntime-gpu)

Board stages need the bitstream, the runner and the model image on the board (bench.py loads
them). Each stage writes a JSON file (environment and every row) and a CSV file (one row per
measurement) in the output folder; results/README.md says where each run is kept.
"""

import csv
import json
import statistics
import struct
import sys
import time
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
OUT = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else ROOT / "results" / "unsorted"
sys.path.insert(0, str(ROOT))

from model.golden.config import MODEL_ID, MODEL_INT8_PATH, MODEL_PATH  # noqa: E402
from model.golden.gemm_job import gemm_job  # noqa: E402
from model.golden.model import SentenceEmbeddingModel  # noqa: E402
from sw.host import model_image, tokenizer_image  # noqa: E402
from sw.host.tpu_jtag import Board  # noqa: E402
from sw.host.tpu_stream import SubJob, pack_job, unpack_job  # noqa: E402

CMD_EMBED = 2
CMD_ADDR, RESULT_ADDR = 0x10900000, 0x10910000
RESULT_HEAD = "<4I16Q12Q6Q6Q6Q"
HIDDEN = 384
TIMES = [
    "total",
    "embedding_lookup",
    "layernorm",
    "quantize",
    "softmax",
    "gelu",
    "residual_add",
    "stream_packing",
    "pl_gemm",
    "cache_maintenance",
    "result_unpacking",
    "mean_pooling",
    "cosine_search",
    "t13",
    "t14",
    "t15",
]
JOBS = ["qkv", "score", "context", "attn_out", "ffn1", "ffn2"]
DOC = ROOT / "sw/data/ch3_EN_BK_Process.clean.txt"
TOKEN_LENGTHS = sorted(set(range(2, 129, 2)) | {3, 5, 7, 9, 127})
ARM_LENGTHS = sorted(set(range(8, 129, 8)) | {2, 4, 127})
LAPTOP_LENGTHS = sorted(set(range(8, 129, 8)) | {2, 4, 127})


def token_ids(tok, n):
    body = tok(DOC.read_text(encoding="utf-8"), add_special_tokens=False)["input_ids"]
    return [tok.cls_token_id] + body[: n - 2] + [tok.sep_token_id]


def board_embed(board, ids, cpu):
    board.write(CMD_ADDR, struct.pack(f"<4I{len(ids)}I", len(ids), 0, 0, cpu, *ids))
    mb = board.command(CMD_EMBED, timeout_ms=120000)
    head_len = struct.calcsize(RESULT_HEAD)
    raw = board.read(RESULT_ADDR, head_len + 4 * HIDDEN)
    head = struct.unpack(RESULT_HEAD, raw[:head_len])
    if mb["failed"] or head[0]:
        raise RuntimeError(f"embed failed: status {head[0]}")
    hz = head[3]
    return dict(
        tokens=head[1],
        jobs=head[2],
        hz=hz,
        ms={n: 1e3 * t / hz for n, t in zip(TIMES, head[4:20])},
        layer_ms=[1e3 * t / hz for t in head[20:32]],
        job_cycles=dict(zip(JOBS, head[32:38])),
        job_ms={n: 1e3 * t / hz for n, t in zip(JOBS, head[38:44])},
        job_bytes=dict(zip(JOBS, head[44:50])),
        emb=np.frombuffer(raw[head_len:], dtype="<i4").astype(np.int64),
    )


def open_board(golden_model):
    img = model_image.build(golden_model)
    img.segments += tokenizer_image.build()
    board = Board()
    board.wait_ready()
    if model_image.ensure(board, img) != 0:
        raise SystemExit("runner rejected the model")
    return board


def cos(a, b):
    a, b = np.asarray(a, np.float64).ravel(), np.asarray(b, np.float64).ravel()
    return float(a @ b / np.linalg.norm(a) / np.linalg.norm(b))


def write_csv(name, rows):
    with open(OUT / name, "w", newline="", encoding="utf-8") as f:
        fields = list(dict.fromkeys(k for r in rows for k in r))  # union, first-seen order
        w = csv.DictWriter(f, fieldnames=fields, restval="")
        w.writeheader()
        w.writerows(rows)


def torch_fp32():
    sys.path.insert(0, str(ROOT / "model/float_ref"))
    from main import SentenceEmbeddingModel as TorchModel
    from main import load_model_from_onnx

    return TorchModel(load_model_from_onnx(MODEL_PATH)).eval()


# ---------------------------------------------------------------- latency vs length (board)
def stage_tokens(repeats=3):
    import torch
    from transformers import AutoTokenizer

    tok = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    golden_model = SentenceEmbeddingModel(MODEL_PATH)
    board = open_board(golden_model)
    runs = []
    try:
        for n in TOKEN_LENGTHS:
            ids = token_ids(tok, n)
            for cpu in (0, 1):
                if cpu == 1 and n not in ARM_LENGTHS:
                    continue
                for rep in range(repeats if cpu == 0 else 1):
                    r = board_embed(board, ids, cpu)
                    r.update(mode="pspl" if cpu == 0 else "arm", rep=rep)
                    runs.append(r)
            print(
                f"  {n:3} tokens  PS+PL "
                f"{runs[-1 if n not in ARM_LENGTHS else -2]['ms']['total']:8.2f} ms",
                flush=True,
            )
    finally:
        board.close()

    print("golden model and PyTorch FP32 ...", flush=True)
    fp32 = torch_fp32()
    acc = {}
    for n in TOKEN_LENGTHS:
        ids = token_ids(tok, n)
        g = golden_model(np.array([ids]))[0].astype(np.int64)
        x = torch.tensor([ids])
        with torch.inference_mode():
            f = fp32(x, attention_mask=torch.ones_like(x))[0].numpy()
        acc[n] = dict(golden=g, fp32=f)

    rows = []
    for r in runs:
        a = acc[r["tokens"]]
        r["bit_exact"] = bool(np.array_equal(r["emb"], a["golden"]))
        r["cos_fp32"] = cos(r["emb"] / 65536, a["fp32"])
        row = dict(
            tokens=r["tokens"],
            mode=r["mode"],
            rep=r["rep"],
            jobs=r["jobs"],
            bit_exact=r["bit_exact"],
            cos_fp32=r["cos_fp32"],
        )
        row.update({f"ms_{k}": v for k, v in r["ms"].items() if not k.startswith("t1")})
        row["ms_ps"] = r["ms"]["total"] - r["ms"]["pl_gemm"] - r["ms"]["cache_maintenance"]
        row.update({f"cycles_{k}": v for k, v in r["job_cycles"].items()})
        row.update({f"jobms_{k}": v for k, v in r["job_ms"].items()})
        row.update({f"bytes_{k}": v for k, v in r["job_bytes"].items()})
        row["layer_ms_mean"] = float(np.mean(r["layer_ms"]))
        rows.append(row)
        r["emb"] = r["emb"].tolist()
    write_csv("sweep_tokens.csv", rows)
    (OUT / "sweep_tokens.json").write_text(
        json.dumps(
            dict(
                date=time.strftime("%Y-%m-%d %H:%M"),
                doc=str(DOC.relative_to(ROOT)),
                note="token ids: [CLS] + first n-2 tokens of the document + [SEP]; "
                "PS+PL repeated, ARM only once; times from the PS generic timer",
                runs=runs,
            )
        ),
        encoding="utf-8",
    )
    bad = [r["tokens"] for r in runs if not r["bit_exact"]]
    print(f"{len(runs)} runs, bit exact: {'all' if not bad else 'NOT ' + str(bad)}")


# ---------------------------------------------------------------- synthetic GEMM jobs (board)
def gemm_shapes():
    s = []
    for k in (16, 32, 64, 128, 256, 384, 512, 768, 1024, 1536):
        s.append(("K", 128, k, 384, 1))
    for n in (16, 32, 64, 128, 256, 384, 768, 1152, 1536):
        s.append(("N", 128, 384, n, 1))
    for m in (1, 8, 16, 32, 48, 64, 80, 96, 112, 128):
        s.append(("M", m, 384, 1536, 1))
    for b in (1, 2, 4, 6, 8, 12):
        s.append(("batch", 128, 32, 128, b))
    return s


def stage_gemm(repeats=3):
    rng = np.random.default_rng(2026)
    golden_model = SentenceEmbeddingModel(MODEL_PATH)
    board = open_board(golden_model)
    rows = []
    try:
        for sweep, m, k, n, batch in gemm_shapes():
            subs = []
            for _ in range(batch):
                subs.append(
                    SubJob(
                        a=rng.integers(-127, 128, (m, k)),
                        b=rng.integers(-127, 128, (k, n)),
                        m_row=rng.integers(1, 64, m),
                        s_row=np.full(m, 6),
                        m_col=rng.integers(1, 128, n),
                        n_col=np.full(n, 16),
                        bias=rng.integers(-1 << 20, 1 << 20, n),
                    )
                )
            job = pack_job(subs)
            want = [gemm_job(s.a, s.b, s.m_row, s.s_row, s.m_col, s.n_col, s.bias)[0] for s in subs]
            for rep in range(repeats):
                out, desc = board.run_one(
                    job.dim_k, job.dim_mt, job.dim_nt, job.batch, job.stream, job.out_len
                )
                got = unpack_job(job, out)
                exact = all(np.array_equal(g, w) for g, w in zip(got, want))
                cycles, ticks, cache = desc[11], desc[14], desc[15]
                ideal = job.dim_mt * job.dim_nt * k * batch  # one k-step per tile per cycle
                macs = m * k * n * batch
                rows.append(
                    dict(
                        sweep=sweep,
                        M=m,
                        K=k,
                        N=n,
                        batch=batch,
                        rep=rep,
                        MT=job.dim_mt,
                        NT=job.dim_nt,
                        in_bytes=len(job.stream),
                        out_bytes=job.out_len,
                        cycles=cycles,
                        pl_us=cycles / 200,
                        job_us=ticks / 99.999,
                        cache_us=cache / 99.999,
                        ideal_cycles=ideal,
                        array_efficiency=ideal / cycles,
                        useful_gmacs=macs / (cycles / 200e6) / 1e9,
                        useful_gmacs_job=macs / (ticks / 99.999e6) / 1e9,
                        in_mb_per_s=len(job.stream) / (ticks / 99.999e6) / 1e6,
                        bit_exact=exact,
                    )
                )
            r = rows[-1]
            print(
                f"  {sweep:5} M={m:3} K={k:4} N={n:4} B={batch:2}: {r['cycles']:8} cycles, "
                f"eff {r['array_efficiency']:.3f}, job {r['job_us']:8.1f} us, exact "
                f"{r['bit_exact']}",
                flush=True,
            )
    finally:
        board.close()
    write_csv("sweep_gemm.csv", rows)
    (OUT / "sweep_gemm.json").write_text(
        json.dumps(
            dict(
                date=time.strftime("%Y-%m-%d %H:%M"),
                note="random INT8 operands; cycles = tpu CYCLES at 200 MHz; job_us = whole job on "
                "the PS "
                "timer (DMA, cache maintenance, polling); ideal = MT*NT*K*batch; peak 256 "
                "MAC/cycle "
                "= 51.2 GMAC/s",
                rows=rows,
            )
        ),
        encoding="utf-8",
    )
    print(f"{len(rows)} jobs, bit exact: {all(r['bit_exact'] for r in rows)}")


# ---------------------------------------------------------------- laptop baselines
def timed(fn, runs):
    for _ in range(3):
        fn()
    s = []
    for _ in range(runs):
        t0 = time.perf_counter()
        fn()
        s.append(1e3 * (time.perf_counter() - t0))
    q = np.percentile(s, [10, 50, 90])
    return dict(median=float(q[1]), p10=float(q[0]), p90=float(q[2]), mean=statistics.mean(s))


def machine_info():
    """CPU, logical/physical cores, OS and memory of the host (Windows or Linux)."""
    import os
    import platform

    cpu = platform.processor()
    try:
        import winreg

        key = winreg.OpenKey(
            winreg.HKEY_LOCAL_MACHINE, r"HARDWARE\DESCRIPTION\System\CentralProcessor\0"
        )
        cpu = winreg.QueryValueEx(key, "ProcessorNameString")[0].strip()
    except ImportError:
        for line in Path("/proc/cpuinfo").read_text().splitlines():
            if line.startswith("model name"):
                cpu = line.split(":", 1)[1].strip()
                break
    return dict(
        date=time.strftime("%Y-%m-%d %H:%M"),
        cpu=cpu,
        logical_cpus=os.cpu_count(),
        os=platform.platform(),
        python=platform.python_version(),
    )


def stage_laptop(runs=30):
    """CPU: batch-1 latency per length (PyTorch FP32, PyTorch dynamic INT8, ONNX Runtime INT8)
    on 1 thread, all physical cores and all logical CPUs; then batched throughput at 128 tokens."""
    import os

    import onnxruntime as ort
    import torch
    from transformers import AutoTokenizer

    tok = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    fp32 = torch_fp32()
    int8 = torch.ao.quantization.quantize_dynamic(fp32, {torch.nn.Linear}, dtype=torch.qint8)
    physical = torch.get_num_threads()
    thread_counts = sorted({1, physical, os.cpu_count()})

    def ort_session(threads):
        so = ort.SessionOptions()
        so.intra_op_num_threads, so.inter_op_num_threads = threads, 1
        return ort.InferenceSession(str(MODEL_INT8_PATH), so, providers=["CPUExecutionProvider"])

    def feeds_of(batch_ids):
        a = np.array(batch_ids, np.int64)
        return {
            "input_ids": a,
            "attention_mask": np.ones_like(a),
            "token_type_ids": np.zeros_like(a),
        }

    rows = []
    for threads in thread_counts:
        torch.set_num_threads(threads)
        sess = ort_session(threads)
        for n in LAPTOP_LENGTHS:
            ids = token_ids(tok, n)
            x = torch.tensor([ids])
            mask = torch.ones_like(x)
            feeds = feeds_of([ids])
            with torch.inference_mode():
                ref = fp32(x, attention_mask=mask)[0].numpy()
                e8 = int8(x, attention_mask=mask)[0].numpy()
                eo = sess.run(None, feeds)[0][0].mean(axis=0)
                for name, fn, emb in (
                    ("torch_fp32", lambda: fp32(x, attention_mask=mask), ref),
                    ("torch_int8", lambda: int8(x, attention_mask=mask), e8),
                    ("ort_int8", lambda: sess.run(None, feeds), eo),
                ):
                    t = timed(fn, runs)
                    rows.append(
                        dict(
                            kind="latency",
                            tokens=n,
                            batch=1,
                            threads=threads,
                            engine=name,
                            runs=runs,
                            cos_fp32=cos(emb, ref),
                            **{f"ms_{k}": v for k, v in t.items()},
                            sentences_per_s=1e3 / t["median"],
                        )
                    )
            print(
                f"  {threads:2}T {n:3} tokens  FP32 {rows[-3]['ms_median']:7.2f}  "
                f"INT8 {rows[-2]['ms_median']:7.2f}  ORT {rows[-1]['ms_median']:7.2f} ms",
                flush=True,
            )
    # throughput: batches of 128-token sentences on all physical cores
    torch.set_num_threads(physical)
    sess = ort_session(physical)
    ids = token_ids(tok, 128)
    for b in (1, 2, 4, 8, 16, 32):
        x = torch.tensor([ids] * b)
        mask = torch.ones_like(x)
        feeds = feeds_of([ids] * b)
        with torch.inference_mode():
            for name, fn in (
                ("torch_fp32", lambda: fp32(x, attention_mask=mask)),
                ("torch_int8", lambda: int8(x, attention_mask=mask)),
                ("ort_int8", lambda: sess.run(None, feeds)),
            ):
                t = timed(fn, max(5, runs // 3))
                rows.append(
                    dict(
                        kind="throughput",
                        tokens=128,
                        batch=b,
                        threads=physical,
                        engine=name,
                        runs=max(5, runs // 3),
                        cos_fp32=float("nan"),
                        **{f"ms_{k}": v for k, v in t.items()},
                        sentences_per_s=1e3 * b / t["median"],
                    )
                )
        print(
            f"  batch {b:2} x 128  FP32 {rows[-3]['sentences_per_s']:6.1f}  "
            f"INT8 {rows[-2]['sentences_per_s']:6.1f}  ORT {rows[-1]['sentences_per_s']:6.1f} "
            "sentences/s",
            flush=True,
        )
    write_csv("sweep_laptop.csv", rows)
    (OUT / "sweep_laptop.json").write_text(
        json.dumps(
            dict(
                **machine_info(),
                physical_threads=physical,
                torch=torch.__version__,
                onnxruntime=ort.__version__,
                ort_model=str(MODEL_INT8_PATH.relative_to(ROOT)),
                note="median/p10/p90 of runs after 3 warm-up runs; tokenizer excluded; cos_fp32 is "
                "the "
                "cosine of the mean-pooled embedding with PyTorch FP32",
                rows=rows,
            )
        ),
        encoding="utf-8",
    )


# ---------------------------------------------------------------- repeatability + SYSMON (board)
def sysmon(board):
    """PS and PL SYSMON: die temperature (C) and PL supplies (V). UltraScale+ AMS registers."""

    def temp(raw):
        return raw * 509.3140064 / 65536 - 280.23087870

    ps, pl = board.read32(0xFFA50800, 1), board.read32(0xFFA50C00, 7)
    return dict(
        t=time.time(),
        ps_temp_c=temp(ps[0]),
        pl_temp_c=temp(pl[0]),
        pl_vccint_v=pl[1] / 65536 * 3,
        pl_vccaux_v=pl[2] / 65536 * 3,
        pl_vccbram_v=pl[6] / 65536 * 3,
    )


def stage_repeat(n128=100, nbench=30, narm=5):
    from transformers import AutoTokenizer

    sys.path.insert(0, str(ROOT / "sw/host"))
    import bench

    tok = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    texts = bench.sentences(tok)
    golden_model = SentenceEmbeddingModel(MODEL_PATH)
    golden = {}
    board = open_board(golden_model)
    runs, temps = [], []
    try:
        temps.append(dict(phase="idle_before", **sysmon(board)))
        plan = [("len128", token_ids(tok, 128), 0, n128)]
        for i, t in enumerate(texts):
            ids = tok(t)["input_ids"]
            plan += [(f"bench{i}", ids, 0, nbench), (f"bench{i}", ids, 1, narm)]
        for name, ids, cpu, reps in plan:
            key = tuple(ids)
            if key not in golden:
                golden[key] = golden_model(np.array([ids]))[0].astype(np.int64)
            for rep in range(reps):
                t0 = time.perf_counter()
                r = board_embed(board, ids, cpu)
                host_ms = 1e3 * (time.perf_counter() - t0)
                runs.append(
                    dict(
                        set=name,
                        tokens=r["tokens"],
                        mode="pspl" if cpu == 0 else "arm",
                        rep=rep,
                        host_roundtrip_ms=host_ms,
                        bit_exact=bool(np.array_equal(r["emb"], golden[key])),
                        **{f"ms_{k}": v for k, v in r["ms"].items() if not k.startswith("t1")},
                        pl_cycles=sum(r["job_cycles"].values()),
                    )
                )
                if rep % 10 == 9:
                    temps.append(
                        dict(phase=f"{name}_{'pspl' if cpu == 0 else 'arm'}_{rep}", **sysmon(board))
                    )
            s = [
                x["ms_total"]
                for x in runs
                if x["set"] == name and x["mode"] == ("pspl", "arm")[cpu]
            ]
            print(
                f"  {name:7} {('PS+PL', 'ARM')[cpu]:5} {len(ids):3} tok: mean {np.mean(s):9.3f} "
                f"std {np.std(s, ddof=1) if len(s) > 1 else 0:7.4f} ms (n={len(s)})",
                flush=True,
            )
        temps.append(dict(phase="after_load", **sysmon(board)))
    finally:
        board.close()
    write_csv("repeat_runs.csv", runs)
    write_csv("sysmon.csv", temps)
    summary = []
    for name in dict.fromkeys(r["set"] for r in runs):
        for mode in ("pspl", "arm"):
            v = np.array([r["ms_total"] for r in runs if r["set"] == name and r["mode"] == mode])
            if len(v) == 0:
                continue
            sd = float(np.std(v, ddof=1)) if len(v) > 1 else 0.0
            summary.append(
                dict(
                    set=name,
                    mode=mode,
                    tokens=next(r["tokens"] for r in runs if r["set"] == name),
                    n=len(v),
                    mean_ms=float(v.mean()),
                    std_ms=sd,
                    min_ms=float(v.min()),
                    max_ms=float(v.max()),
                    median_ms=float(np.median(v)),
                    ci95_ms=1.96 * sd / np.sqrt(len(v)),
                    sentences_per_s=1e3 / float(v.mean()),
                )
            )
    write_csv("repeat_summary.csv", summary)
    (OUT / "repeat.json").write_text(
        json.dumps(
            dict(
                date=time.strftime("%Y-%m-%d %H:%M"),
                note="board times from the PS timer; host_roundtrip_ms includes JTAG transfers and "
                "is not "
                "a board latency; SYSMON over JTAG while the runner is idle between commands",
                summary=summary,
                sysmon=temps,
                runs=runs,
            )
        ),
        encoding="utf-8",
    )
    print(f"{len(runs)} runs, bit exact: {all(r['bit_exact'] for r in runs)}")


# ---------------------------------------------------------------- denser GEMM grid (board)
def stage_grid():
    rng = np.random.default_rng(7)
    golden_model = SentenceEmbeddingModel(MODEL_PATH)
    board = open_board(golden_model)
    shapes = [
        ("KxN", 128, k, n, 2)
        for k in (16, 32, 64, 128, 256, 384, 512, 768, 1024, 1536)
        for n in (16, 32, 64, 128, 256, 384, 768, 1152, 1536)
    ]
    shapes += [("M", m, 384, 384, 1) for m in range(1, 129)]
    rows = []
    try:
        for sweep, m, k, n, reps in shapes:
            s = SubJob(
                a=rng.integers(-127, 128, (m, k)),
                b=rng.integers(-127, 128, (k, n)),
                m_row=rng.integers(1, 64, m),
                s_row=np.full(m, 6),
                m_col=rng.integers(1, 128, n),
                n_col=np.full(n, 16),
                bias=rng.integers(-1 << 20, 1 << 20, n),
            )
            job = pack_job([s])
            want = gemm_job(s.a, s.b, s.m_row, s.s_row, s.m_col, s.n_col, s.bias)[0]
            for rep in range(reps):
                out, desc = board.run_one(
                    job.dim_k, job.dim_mt, job.dim_nt, 1, job.stream, job.out_len
                )
                cycles, ticks = desc[11], desc[14]
                ideal = job.dim_mt * job.dim_nt * k
                rows.append(
                    dict(
                        sweep=sweep,
                        M=m,
                        K=k,
                        N=n,
                        rep=rep,
                        MT=job.dim_mt,
                        NT=job.dim_nt,
                        in_bytes=len(job.stream),
                        out_bytes=job.out_len,
                        cycles=cycles,
                        job_us=ticks / 99.999,
                        cache_us=desc[15] / 99.999,
                        ideal_cycles=ideal,
                        array_efficiency=ideal / cycles,
                        useful_gmacs=m * k * n / (cycles / 200e6) / 1e9,
                        useful_gmacs_job=m * k * n / (ticks / 99.999e6) / 1e9,
                        ops_per_byte=2 * m * k * n / (len(job.stream) + job.out_len),
                        bit_exact=bool(np.array_equal(unpack_job(job, out)[0], want)),
                    )
                )
            if sweep == "KxN" or m % 16 == 0:
                r = rows[-1]
                print(
                    f"  {sweep:3} M={m:3} K={k:4} N={n:4}: {r['cycles']:8} cyc, eff "
                    f"{r['array_efficiency']:.3f}, {r['useful_gmacs_job']:5.1f} GMAC/s job",
                    flush=True,
                )
    finally:
        board.close()
    write_csv("grid_gemm.csv", rows)
    (OUT / "grid_gemm.json").write_text(
        json.dumps(
            dict(
                date=time.strftime("%Y-%m-%d %H:%M"),
                note="as sweep_gemm.json; KxN at M=128, M sweep at "
                "K=N=384; ops_per_byte counts 2 ops per MAC over the input stream and output bytes",
                rows=rows,
            )
        ),
        encoding="utf-8",
    )
    print(f"{len(rows)} jobs, bit exact: {all(r['bit_exact'] for r in rows)}")


# ---------------------------------------------------------------- ARM only at every length (board)
def stage_arm():
    from transformers import AutoTokenizer

    tok = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    golden_model = SentenceEmbeddingModel(MODEL_PATH)
    board = open_board(golden_model)
    rows = []
    try:
        for n in TOKEN_LENGTHS:
            ids = token_ids(tok, n)
            g = golden_model(np.array([ids]))[0].astype(np.int64)
            for cpu in (0, 1):
                r = board_embed(board, ids, cpu)
                row = dict(
                    tokens=n,
                    mode=("pspl", "arm")[cpu],
                    bit_exact=bool(np.array_equal(r["emb"], g)),
                    **{f"ms_{k}": v for k, v in r["ms"].items() if not k.startswith("t1")},
                )
                row["ms_ps"] = row["ms_total"] - row["ms_pl_gemm"] - row["ms_cache_maintenance"]
                rows.append(row)
            print(
                f"  {n:3} tokens  PS+PL {rows[-2]['ms_total']:8.2f}  ARM "
                f"{rows[-1]['ms_total']:9.2f} ms  "
                f"x{rows[-1]['ms_total'] / rows[-2]['ms_total']:.1f}",
                flush=True,
            )
    finally:
        board.close()
    write_csv("sweep_arm.csv", rows)
    print(f"{len(rows)} runs, bit exact: {all(r['bit_exact'] for r in rows)}")


# ---------------------------------------------------------------- GPU baseline (laptop, CUDA)
class GpuPower:
    """Samples nvidia-smi (board power, SM clock, utilization) every 100 ms in the background."""

    def __init__(self):
        import subprocess

        self.proc = subprocess.Popen(
            [
                "nvidia-smi",
                "--query-gpu=timestamp,power.draw,clocks.sm,utilization.gpu,temperature.gpu",
                "--format=csv,noheader,nounits",
                "-lms",
                "100",
            ],
            stdout=subprocess.PIPE,
            text=True,
        )
        self.samples = []
        import threading

        self.thread = threading.Thread(target=self._read, daemon=True)
        self.thread.start()

    def _read(self):
        for line in self.proc.stdout:
            f = [v.strip() for v in line.split(",")]
            try:
                self.samples.append(
                    (time.time(), float(f[1]), float(f[2]), float(f[3]), float(f[4]))
                )
            except (ValueError, IndexError):
                pass

    def window(self, t0, t1):
        s = [x for x in self.samples if t0 <= x[0] <= t1]
        if not s:
            return dict(
                power_w=float("nan"),
                sm_mhz=float("nan"),
                util_pct=float("nan"),
                temp_c=float("nan"),
                power_samples=0,
            )
        return dict(
            power_w=statistics.mean(x[1] for x in s),
            sm_mhz=statistics.mean(x[2] for x in s),
            util_pct=statistics.mean(x[3] for x in s),
            temp_c=max(x[4] for x in s),
            power_samples=len(s),
        )

    def stop(self):
        self.proc.terminate()


def stage_gpu(runs=50):
    """CUDA GPU: PyTorch FP32 and FP16 and ONNX Runtime CUDA FP32, batch-1 latency per length
    and batched throughput at 128 tokens, with the GPU board power from nvidia-smi."""
    import onnxruntime as ort
    import torch
    from transformers import AutoTokenizer

    if not torch.cuda.is_available():
        raise SystemExit("no CUDA GPU visible to PyTorch")
    if hasattr(ort, "preload_dlls"):
        ort.preload_dlls()
    tok = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    cpu_ref = torch_fp32()
    dev = torch.device("cuda")
    models = {"gpu_fp32": torch_fp32().to(dev), "gpu_fp16": torch_fp32().half().to(dev)}
    sess = ort.InferenceSession(str(MODEL_PATH), providers=["CUDAExecutionProvider"])
    if sess.get_providers()[0] != "CUDAExecutionProvider":
        raise SystemExit(f"ONNX Runtime fell back to {sess.get_providers()}")
    power = GpuPower()
    time.sleep(2)
    idle = power.window(time.time() - 1.5, time.time())

    def timed_cuda(fn, n_runs):
        for _ in range(10):
            fn()
        torch.cuda.synchronize()
        s = []
        t_start = time.time()
        # at least n_runs runs and 2 s, so that nvidia-smi (100 ms) gives enough power samples
        while len(s) < n_runs or time.time() - t_start < 2.0:
            t0 = time.perf_counter()
            fn()
            torch.cuda.synchronize()
            s.append(1e3 * (time.perf_counter() - t0))
        q = np.percentile(s, [10, 50, 90])
        return dict(
            median=float(q[1]), p10=float(q[0]), p90=float(q[2]), mean=statistics.mean(s), n=len(s)
        ), (t_start, time.time())

    def engines(batch_ids):
        xd = torch.tensor(batch_ids, device=dev)
        md = torch.ones_like(xd)
        a = np.array(batch_ids, np.int64)
        feeds = {
            "input_ids": a,
            "attention_mask": np.ones_like(a),
            "token_type_ids": np.zeros_like(a),
        }
        out = {name: (lambda m=m: m(xd, attention_mask=md)) for name, m in models.items()}
        out["ort_cuda_fp32"] = lambda: sess.run(None, feeds)
        return out

    rows = []
    try:
        with torch.inference_mode():
            for n in LAPTOP_LENGTHS:
                ids = token_ids(tok, n)
                x = torch.tensor([ids])
                ref = cpu_ref(x, attention_mask=torch.ones_like(x))[0].numpy()
                for name, fn in engines([ids]).items():
                    o = fn()
                    emb = (
                        o[0][0].mean(axis=0)
                        if name.startswith("ort")
                        else o[0].float().cpu().numpy()
                    )
                    t, (t0, t1) = timed_cuda(fn, runs)
                    rows.append(
                        dict(
                            kind="latency",
                            tokens=n,
                            batch=1,
                            engine=name,
                            runs=runs,
                            cos_fp32=cos(emb, ref),
                            **{f"ms_{k}": v for k, v in t.items()},
                            sentences_per_s=1e3 / t["median"],
                            **power.window(t0, t1),
                        )
                    )
                print(
                    f"  {n:3} tokens  FP32 {rows[-3]['ms_median']:6.2f}  FP16 "
                    f"{rows[-2]['ms_median']:6.2f}  ORT {rows[-1]['ms_median']:6.2f} ms",
                    flush=True,
                )
            ids = token_ids(tok, 128)
            for b in (1, 2, 4, 8, 16, 32, 64):
                for name, fn in engines([ids] * b).items():
                    try:
                        t, (t0, t1) = timed_cuda(fn, runs)
                    except (torch.OutOfMemoryError, RuntimeError) as e:  # 4 GB card
                        print(f"  batch {b} {name}: {type(e).__name__}", flush=True)
                        torch.cuda.empty_cache()
                        continue
                    pw = power.window(t0, t1)
                    rows.append(
                        dict(
                            kind="throughput",
                            tokens=128,
                            batch=b,
                            engine=name,
                            runs=runs,
                            cos_fp32=float("nan"),
                            **{f"ms_{k}": v for k, v in t.items()},
                            sentences_per_s=1e3 * b / t["median"],
                            **pw,
                            energy_mj_per_sentence=pw["power_w"] * t["median"] / b,
                        )
                    )
                print(
                    f"  batch {b:2} x 128  "
                    + "  ".join(
                        f"{r['engine']} {r['sentences_per_s']:7.1f}/s {r['power_w']:5.1f} W"
                        for r in rows
                        if r["kind"] == "throughput" and r["batch"] == b
                    ),
                    flush=True,
                )
    finally:
        power.stop()
    write_csv("sweep_gpu.csv", rows)
    (OUT / "sweep_gpu.json").write_text(
        json.dumps(
            dict(
                **machine_info(),
                gpu=torch.cuda.get_device_name(0),
                torch=torch.__version__,
                cuda=torch.version.cuda,
                onnxruntime=ort.__version__,
                idle=idle,
                note="model/float_ref model on CUDA, FP32 and .half(), and ONNX Runtime CUDA EP on "
                "the "
                "FP32 ONNX graph; median/p10/p90 of runs after 10 warm-up runs, "
                "torch.cuda.synchronize() after each run; tokenizer and the host-to-GPU copy of "
                "the ids excluded for PyTorch (ORT copies its inputs inside run); power is the "
                "nvidia-smi board power averaged over the timed runs; cos_fp32 against the CPU "
                "FP32 model",
                rows=rows,
            )
        ),
        encoding="utf-8",
    )


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    if sys.argv[1] == "gpu":
        stage_gpu()
        sys.exit()
    {
        "tokens": stage_tokens,
        "gemm": stage_gemm,
        "laptop": stage_laptop,
        "repeat": stage_repeat,
        "grid": stage_grid,
        "arm": stage_arm,
    }[sys.argv[1]]()
