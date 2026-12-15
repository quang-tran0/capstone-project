"""Per-module code coverage of an xcrg HTML report, as CSV.

    python hw/sim/xsim_cov_summary.py hw/sim/xsim/cov_reports/snap_default/codeCoverageReport

The reports are written by `COV=1 bash hw/sim/xsim_regress.sh ...` (Vivado xsim 2025.1, code
coverage types statement, branch, condition and toggle), one per elaborated parameter set
(snapshot): xcrg 2025.1 crashes when it merges snapshots of different parameters.

One CSV line per module variant (a parameter set elaborated separately is its own variant), read
from the module pages of the report: instances, then covered and total items for statements,
branches and conditions, and covered and total transitions for toggle (0->1 and 1->0 of every
bit). A total of 0 means the module has no item of that kind (for example no branch in a module
that only connects others). Testbench, protocol-checker and bind modules are marked `tb`.
"""

import csv
import html
import re
import sys
from pathlib import Path

RTL = {
    "pe", "systolic_array", "skew_buffer", "array_drain", "rescale_unit", "gemm_tile",
    "a_buffer", "b_tile_buffer", "gemm_loader", "out_packer", "gemm_ctrl", "axil_regs",
    "sync_fifo", "tpu_top",
}
KINDS = {
    "statement": r"Statement Coverage Summary for Module : [^|]+\|Total Lines \|Total Statements "
                 r"\|Covered Statements \|Uncovered Statements \|Statement Coverage Score \|"
                 r"\d+\|(\d+)\|(\d+)\|",
    "branch": r"Branch Coverage Summary for Module : [^|]+\|Total Branches \|Covered Branches "
              r"\|Uncovered Branches \|Branch Coverage Score \|(\d+)\|(\d+)\|",
    "condition": r"Condition Coverage Summary for Module : [^|]+\|Total Conditions \|Covered "
                 r"Conditions \|Uncovered Conditions \|Condition Coverage Score \|(\d+)\|(\d+)\|",
    "toggle": r"Toggle Coverage Summary for Module : .*?\|Total Bits \|(\d+)\|(\d+)\|",
}


def page_text(path):
    raw = path.read_text(encoding="utf-8", errors="replace")
    text = html.unescape(re.sub(r"<[^>]+>", "|", raw))
    text = re.sub(r"\s+", " ", text)
    return re.sub(r"(\|\s*)+", "|", text)


def modules(report_dir):
    """(name, instances, items) per row of modules.html, items read from the module's page."""
    report = Path(report_dir)
    page = (report / "modules.html").read_text(encoding="utf-8", errors="replace")
    for tr in re.findall(r"<tr[^>]*>(.*?)</tr>", page, re.S):
        cells = [
            " ".join(html.unescape(re.sub(r"<[^>]+>", " ", c)).split())
            for c in re.findall(r"<td[^>]*>(.*?)</td>", tr, re.S)
        ]
        if len(cells) < 8 or not cells[0].isdigit():
            continue
        mid = cells[0]
        files = [report / f"mod{mid}.html"] + sorted(report.glob(f"mod{mid}_*.html"))
        text = " ".join(page_text(f) for f in files if f.exists())
        items = {}
        for kind, pattern in KINDS.items():
            m = re.search(pattern, text)
            if not m:
                items[kind] = (0, 0)
            else:
                items[kind] = (int(m.group(2)), int(m.group(1)))  # covered, total
        yield cells[1], int(cells[2]), items


def main():
    out = csv.writer(sys.stdout, lineterminator="\n")
    out.writerow(["module", "variant", "kind", "instances",
                  "stmt_cov", "stmt_total", "branch_cov", "branch_total",
                  "cond_cov", "cond_total", "toggle_cov", "toggle_total"])
    for name, count, items in modules(sys.argv[1]):
        base = re.sub(r"(_default)?(\(.*\))?$", "", name)
        variant = name[len(base):].removeprefix("_default") or "default"
        kind = "rtl" if base in RTL else "tb"
        cells = [v for k in KINDS for v in items[k]]
        out.writerow([base, variant, kind, count, *cells])


if __name__ == "__main__":
    main()
