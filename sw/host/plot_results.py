"""Tables for the charts of the report, from the raw runs in results/.

    python sw/host/plot_results.py

Reads the board run (results/2026-12-12-kv260-board/), the measured power of the final board run
(results/2026-12-13-kv260-board/power/) and the host run (results/2026-12-13-host-cpu-gpu/, if
present) and writes small CSV files in docs/report/figures/data/, which the pgfplots figures of
chapter 6 read, and the tables docs/report/tables/latency-host.tex, power-board.tex and
accuracy-bench.tex (benchmark accuracy, results/2026-12-13-accuracy-benchmarks/). It also
reads the token sweep of the final board run (results/2026-12-13-kv260-board/) for the chart of
accuracy against sentence length. Every
number in a chart therefore comes from a file in results/, through this script only (no
hand-typed values).
"""

import csv
import json
import statistics
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BOARD = ROOT / "results/2026-12-12-kv260-board"
HOST = ROOT / "results/2026-12-13-host-cpu-gpu"
POWER = ROOT / "results/2026-12-13-kv260-board/power"
ACCURACY = ROOT / "results/2026-12-13-accuracy-benchmarks"
OUT = ROOT / "docs/report/figures/data"

# PS operations grouped as in tab:breakdown of the report; the rest of ms_ps goes to "other".
PS_GROUPS = {
    "quantize": ["ms_quantize"],
    "softmax": ["ms_softmax"],
    "layernorm": ["ms_layernorm"],
    "gelu": ["ms_gelu"],
    "streams": ["ms_stream_packing", "ms_result_unpacking", "ms_cache_maintenance"],
}


def read(path):
    with open(path, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def write(name, header, rows):
    OUT.mkdir(parents=True, exist_ok=True)
    with open(OUT / name, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(header)
        for r in rows:
            w.writerow([f"{v:.6g}" if isinstance(v, float) else v for v in r])
    print(f"wrote {OUT.relative_to(ROOT) / name} ({len(rows)} rows)")


def board_latency():
    """Latency vs length, PS+PL and ARM only, and the PS breakdown of the PS+PL runs."""
    runs = read(BOARD / "sweep_arm.csv")
    by = defaultdict(dict)
    for r in runs:
        by[int(r["tokens"])][r["mode"]] = r
    rows, parts = [], []
    for n in sorted(by):
        p, a = by[n]["pspl"], by[n]["arm"]
        pspl, arm = float(p["ms_total"]), float(a["ms_total"])
        rows.append([n, pspl, arm, arm / pspl])
        grouped = {g: sum(float(p[c]) for c in cols) for g, cols in PS_GROUPS.items()}
        # everything not listed (embedding lookup, residual, pooling, timer gaps)
        other = pspl - float(p["ms_pl_gemm"]) - sum(grouped.values())
        parts.append([n, *grouped.values(), other, float(p["ms_pl_gemm"])])
    write("board-latency.csv", ["tokens", "pspl_ms", "arm_ms", "speedup"], rows)
    write("board-breakdown.csv", ["tokens", *PS_GROUPS, "other", "pl_gemm"], parts)


def gemm_efficiency():
    """Array efficiency vs K for each N (M = 128), and vs M (K = N = 384)."""
    grid = read(BOARD / "grid_gemm.csv")
    eff = defaultdict(list)
    for r in grid:
        if r["sweep"] == "KxN":
            eff[(int(r["K"]), int(r["N"]))].append(float(r["array_efficiency"]))
    ks = sorted({k for k, _ in eff})
    ns = [64, 384, 1536]
    write(
        "gemm-eff-k.csv",
        ["K", *[f"n{n}" for n in ns]],
        [[k, *[100 * statistics.mean(eff[(k, n)]) for n in ns]] for k in ks],
    )
    by_m = defaultdict(list)
    for r in grid:
        if r["sweep"] == "M":
            by_m[int(r["M"])].append((float(r["array_efficiency"]), float(r["useful_gmacs"])))
    write(
        "gemm-eff-m.csv",
        ["M", "eff", "gmacs"],
        [
            [m, 100 * statistics.mean(e for e, _ in v), statistics.mean(g for _, g in v)]
            for m, v in sorted(by_m.items())
        ],
    )


def host_latency():
    """Batch-1 latency vs length of the CPU and GPU engines, next to the board."""
    cpu_path, gpu_path = HOST / "sweep_laptop.csv", HOST / "sweep_gpu.csv"
    if not cpu_path.exists():
        print("no host CPU run yet: skipping host charts")
        return
    lat = defaultdict(dict)
    cpu = read(cpu_path)
    threads = sorted({int(r["threads"]) for r in cpu})
    physical = sorted(threads)[1] if len(threads) > 2 else max(threads)
    cols = []
    for r in cpu:
        if r["kind"] != "latency":
            continue
        t = int(r["threads"])
        if t not in (1, physical):
            continue
        name = f"cpu_{r['engine']}_{t}t"
        lat[int(r["tokens"])][name] = float(r["ms_median"])
        if name not in cols:
            cols.append(name)
    if gpu_path.exists():
        for r in read(gpu_path):
            if r["kind"] == "latency":
                lat[int(r["tokens"])][r["engine"]] = float(r["ms_median"])
                if r["engine"] not in cols:
                    cols.append(r["engine"])
    board = {int(r["tokens"]): r for r in read(OUT / "board-latency.csv")}
    rows = []
    for n in sorted(lat):
        b = board.get(n)
        rows.append(
            [
                n,
                float(b["pspl_ms"]) if b else "nan",
                float(b["arm_ms"]) if b else "nan",
                *[lat[n].get(c, "nan") for c in cols],
            ]
        )
    write("host-latency.csv", ["tokens", "pspl_ms", "arm_ms", *cols], rows)

    # Panel (b) of perf_host: the same runs at the input limit of 128 tokens, one bar per
    # platform (idx = bar position). Platforms missing from the runs are skipped.
    at = dict(zip(["tokens", "pspl_ms", "arm_ms", *cols], rows[-1]))
    bars = [("arm_ms", "KV260 ARM only"), ("pspl_ms", "KV260 PS+PL"),
            ("cpu_ort_int8_1t", "CPU 1 thread"), ("cpu_ort_int8_6t", "CPU 6 threads"),
            ("ort_cuda_fp32", "GPU")]
    if at["tokens"] == 128:
        write(
            "host-128.csv",
            ["idx", "ms", "label"],
            [[i, at[k], name] for i, (k, name) in enumerate(bars, 1) if at.get(k, "nan") != "nan"],
        )

    tput = defaultdict(dict)
    tcols = []
    for path in (cpu_path, gpu_path):
        if not path.exists():
            continue
        for r in read(path):
            if r["kind"] != "throughput":
                continue
            name = ("cpu_" if path == cpu_path else "") + r["engine"]
            tput[int(r["batch"])][name] = float(r["sentences_per_s"])
            if name not in tcols:
                tcols.append(name)
    write(
        "host-throughput.csv",
        ["batch", *tcols],
        [[b, *[tput[b].get(c, "nan") for c in tcols]] for b in sorted(tput)],
    )


TABLE_LENGTHS = [8, 16, 32, 64, 96, 128]


def fmt(v):
    """Milliseconds for a table: 2 decimals below 100, 1 below 1000, thin-space thousands."""
    if v != v:  # nan
        return "--"
    if v >= 1000:
        return f"{v:,.0f}".replace(",", "\\,")
    return f"{v:.1f}" if v >= 100 else f"{v:.2f}"


def host_table():
    """tables/latency-host.tex, rows of tab:latency-cpu (ms): board PS+PL, board ARM only, their
    ratio, then the idle laptop CPU (D010): PyTorch FP32 1T, PyTorch INT8 1T, ONNX Runtime INT8
    1T and on the physical cores. The laptop columns of bench.json are not used: the laptop ran
    other jobs during that board session (data-log D012)."""
    path = OUT / "host-latency.csv"
    if not path.exists():
        return
    rows = {int(r["tokens"]): r for r in read(path)}
    first = rows[next(iter(rows))]
    ort_cores = [c for c in first if c.startswith("cpu_ort_int8_") and c != "cpu_ort_int8_1t"]
    cols = ["cpu_torch_fp32_1t", "cpu_torch_int8_1t", "cpu_ort_int8_1t", *ort_cores]
    lines = ["% Generated by sw/host/plot_results.py from results/; do not edit."]
    for n in TABLE_LENGTHS:
        if n not in rows:
            continue
        r = rows[n]
        pspl, arm = float(r["pspl_ms"]), float(r["arm_ms"])
        board = [fmt(pspl), fmt(arm), f"{arm / pspl:.0f}$\\times$"]
        laptop = [fmt(float(r.get(c, "nan"))) for c in cols]
        lines.append(f"{n} & " + " & ".join(board + laptop) + "\\\\")
    cols = ["pspl_ms", "arm_ms", "ratio", *cols]
    out = ROOT / "docs/report/tables/latency-host.tex"
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote {out.relative_to(ROOT)} (columns: {', '.join(cols)})")


# GEMM job shapes of power.py, in the order of a layer, with their names in the report
POWER_JOBS = [
    ("qkv", "$Q$, $K$, $V$"),
    ("scores", "scores $QK^T$"),
    ("context", "context $PV$"),
    ("attn_out", "attention output"),
    ("ffn_up", "\\acs{ffn} up"),
    ("ffn_down", "\\acs{ffn} down"),
]


def power_table():
    """tables/power-board.tex: measured SOM power (INA260) of the GEMM jobs and of a sentence."""
    if not (POWER / "power_gemm.csv").exists():
        return
    gemm = read(POWER / "power_gemm.csv")
    summary = {r["mode"]: r for r in read(POWER / "power_summary.csv")}
    idle = statistics.fmean(float(r["mean_w"]) for m, r in summary.items() if m.startswith("idle"))

    def mean(rows, key):
        return statistics.fmean(float(r[key]) for r in rows)

    lines = ["% Generated by sw/host/plot_results.py from results/; do not edit."]
    lines.append(f"Idle (runner waiting) & & & & {idle:.3f} & & \\\\")
    lines.append("\\midrule")
    for key, name in POWER_JOBS:
        g = [r for r in gemm if r["shape"] == key]
        m, k, n, b = (g[0][c] for c in ("M", "K", "N", "batch"))
        shape = f"${m}\\times{k}\\times{n}$" + (f", {b}$\\times$" if b != "1" else "")
        w = mean(g, "mean_w")
        lines.append(
            f"{name} & {shape} & {mean(g, 'job_ms'):.3f} & {mean(g, 'gops') / 2:.1f} & "
            f"{w:.3f} & ${w - idle:+.2f}$ & {mean(g, 'energy_mj_per_job'):.2f}\\\\"
        )
    lines.append("\\midrule")
    for mode, name in (
        ("pspl", "Sentence, with the \\acs{pl}"),
        ("arm", "Sentence, \\acs{cpu} only"),
    ):
        r = summary[mode]
        w = float(r["mean_w"])
        energy = f"{float(r['energy_mj']):,.0f}".replace(",", "\\,")
        lines.append(
            f"{name} & 128 tokens & {fmt(float(r['latency_ms']))} & & {w:.3f} & "
            f"${w - idle:+.2f}$ & {energy}\\\\"
        )
    out = ROOT / "docs/report/tables/power-board.tex"
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote {out.relative_to(ROOT)} (idle {idle:.3f} W)")


ACC_ENGINES = ["fp32", "golden", "ort_int8", "torch_int8"]
ACC_LANG = {
    "en": "English",
    "de": "German",
    "es": "Spanish",
    "fr": "French",
    "zh": "Chinese",
    "vie": "Vietnamese",
    "deu": "German",
    "cmn": "Chinese",
}


def accuracy_table():
    """tables/accuracy-bench.tex: STS-B and Tatoeba scores of the four engines of accuracy.py."""
    path = ACCURACY / "metrics.json"
    if not path.exists():
        return
    data = json.loads(path.read_text(encoding="utf-8"))
    by = {(r["dataset"], r["engine"]): r for r in data["metrics"]}
    datasets = sorted({d for d, _ in by})
    lines = ["% Generated by sw/host/plot_results.py from results/; do not edit."]
    sts = [d for d in datasets if d.startswith("stsb")]
    tat = [d for d in datasets if d.startswith("tatoeba")]
    order = ["en", "de", "es", "fr", "zh", "vie", "deu", "cmn"]
    sts.sort(key=lambda d: order.index(d.split("-")[1]))
    tat.sort(key=lambda d: order.index(d.split("-")[1]))
    ncol = 1 + len(ACC_ENGINES)

    def group(title, first=False):
        # Benchmark name as a row of its own, so the data column stays narrow.
        if not first:
            lines.append("\\addlinespace")
        lines.append(f"\\multicolumn{{{ncol}}}{{@{{}}l}}{{\\textit{{{title}}}}}\\\\")

    def row(label, cells):
        lines.append(f"\\quad {label} & " + " & ".join(cells) + "\\\\")

    group("\\acs{sts} benchmark, Spearman $\\times 100$", first=True)
    for d in sts:
        vals = [100 * by[d, e]["spearman"] for e in ACC_ENGINES]
        row(ACC_LANG[d.split("-")[1]], [f"{v:.2f}" for v in vals])
    group("Tatoeba, Recall@1 (\\%)")
    for d in tat:
        vals = [50 * (by[d, e]["x2eng_r1"] + by[d, e]["eng2x_r1"]) for e in ACC_ENGINES]
        row(f"{ACC_LANG[d.split('-')[1]]}--English", [f"{v:.2f}" for v in vals])
    cos = data["cosine_with_fp32"]
    n = f"{data['sentences']:,}".replace(",", "\\,")
    group(f"Cosine with float32, {n} sentences")
    for key, name in (("mean", "Mean"), ("min", "Minimum")):
        row(name, ["1"] + [f"{cos[e][key]:.4f}" for e in ACC_ENGINES[1:]])
    below = [f"{100 * cos[e]['below_0998'] / data['sentences']:.1f}" for e in ACC_ENGINES[1:]]
    row("Below 0.998 (\\%)", ["0"] + below)
    out = ROOT / "docs/report/tables/accuracy-bench.tex"
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote {out.relative_to(ROOT)} ({len(sts)} STS sets, {len(tat)} Tatoeba sets)")


# ---------------- accuracy against sentence length (chapter 6) ----------------

FINAL = ROOT / "results/2026-12-13-kv260-board"


def accuracy_length():
    """Cosine with float32 against sentence length: token sweep (final run) and RAG chunks."""
    by = defaultdict(list)
    for r in read(FINAL / "sweep_tokens.csv"):
        if r["mode"] == "pspl" and r["cos_fp32"]:
            by[int(r["tokens"])].append(float(r["cos_fp32"]))
    write("acc-length-sweep.csv", ["tokens", "cos"], [[n, min(v)] for n, v in sorted(by.items())])
    acc = json.loads((BOARD / "rag_process.json").read_text(encoding="utf-8"))["accuracy"]
    rows = sorted(zip(acc["tokens_per_text"], acc["cos_per_text"]))
    write("acc-length-rag.csv", ["tokens", "cos"], [[int(n), float(c)] for n, c in rows])


if __name__ == "__main__":
    board_latency()
    gemm_efficiency()
    host_latency()
    host_table()
    power_table()
    accuracy_table()
    accuracy_length()
