"""Tables for the charts of the report, from the raw runs in results/.

    python sw/host/plot_results.py

Reads the board run (results/2026-12-12-kv260-board/) and the host run
(results/2026-12-13-host-cpu-gpu/, if present) and writes small CSV files in
docs/report/figures/data/, which the pgfplots figures of chapter 6 read. Every number in a chart
therefore comes from a file in results/, through this script only (no hand-typed values).
"""

import csv
import statistics
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BOARD = ROOT / "results/2026-12-12-kv260-board"
HOST = ROOT / "results/2026-12-13-host-cpu-gpu"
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
    """tables/latency-host.tex: board vs this laptop's CPU and GPU at a few lengths (ms)."""
    path = OUT / "host-latency.csv"
    if not path.exists():
        return
    rows = {int(r["tokens"]): r for r in read(path)}
    cols = ["pspl_ms", "cpu_torch_fp32_1t", "cpu_torch_int8_1t", "cpu_ort_int8_1t"]
    cols += [c for c in rows[next(iter(rows))] if c.startswith("cpu_ort_int8_") and c != cols[-1]]
    cols += ["gpu_fp32", "gpu_fp16", "ort_cuda_fp32"]
    lines = ["% Generated by sw/host/plot_results.py from results/; do not edit."]
    for n in TABLE_LENGTHS:
        if n not in rows:
            continue
        lines.append(
            f"{n} & " + " & ".join(fmt(float(rows[n].get(c, "nan"))) for c in cols) + "\\\\"
        )
    out = ROOT / "docs/report/tables/latency-host.tex"
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote {out.relative_to(ROOT)} (columns: {', '.join(cols)})")


if __name__ == "__main__":
    board_latency()
    gemm_efficiency()
    host_latency()
    host_table()
