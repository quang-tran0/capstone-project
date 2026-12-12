"""Systematic search on OpenAlex: keyword queries + citation snowballing from seed papers."""

import json
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

OUT = Path(sys.argv[1])
OUT.mkdir(parents=True, exist_ok=True)
UA = {"User-Agent": "literature-review-script/1.0"}
BASE = "https://api.openalex.org/works"
SELECT = "id,doi,title,publication_year,primary_location,cited_by_count,abstract_inverted_index,type,referenced_works"

QUERIES = [
    "FPGA BERT accelerator",
    "FPGA transformer accelerator",
    "FPGA transformer encoder inference",
    "FPGA attention accelerator",
    "FPGA self-attention hardware",
    "integer-only transformer hardware",
    "quantized BERT FPGA",
    "INT8 transformer FPGA",
    "FPGA sentence embedding",
    "FPGA sentence-BERT",
    "FPGA semantic search transformer",
    "FPGA retrieval augmented generation",
    "edge transformer accelerator Zynq",
    "Zynq UltraScale+ transformer",
    "KV260 accelerator",
    "systolic array transformer FPGA",
    "softmax hardware FPGA transformer",
    "layer normalization hardware accelerator transformer",
    "GELU hardware approximation FPGA",
    "FPGA NLP accelerator",
    "FPGA language model inference edge",
    "MiniLM hardware accelerator",
    "DistilBERT FPGA",
    "TinyBERT FPGA",
    "MobileBERT accelerator FPGA",
    "FPGA vision transformer accelerator quantized",
    "heterogeneous CPU FPGA transformer",
    "bit-accurate fixed-point transformer FPGA",
    "dynamic quantization per-token hardware accelerator",
]
SEEDS = {  # title search to locate seed works
    "I-BERT": "I-BERT: Integer-only BERT Quantization",
    "FQ-BERT": "Hardware Acceleration of Fully Quantized BERT for Efficient Natural Language Processing",
    "FTRANS": "FTRANS: energy-efficient acceleration of transformers using FPGA",
    "NPE": "NPE overlay processor natural language processing FPGA Khan",
    "KV260-2025": "FPGA-Based Tiled Matrix Multiplication Accelerator for Transformer Self-Attention on the Xilinx KV260",
    "A3": "A3: Accelerating Attention Mechanisms in Neural Networks with Approximation",
    "SpAtten": "SpAtten: Efficient Sparse Attention Architecture with Cascade Token and Head Pruning",
    "Sentence-BERT": "Sentence-BERT: Sentence Embeddings using Siamese BERT-Networks",
    "ViTAccel-Auto": "Auto-ViT-Acc: An FPGA-Aware Automatic Acceleration Framework for Vision Transformer",
}


def get(params):
    url = BASE + "?" + urllib.parse.urlencode(params)
    for attempt in range(5):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=60) as r:
                return json.load(r)
        except Exception:  # noqa: BLE001
            time.sleep(5 * (attempt + 1))
    print("FAILED", url, file=sys.stderr)
    return {"results": []}


def abstract(inv):
    if not inv:
        return ""
    pos = {}
    for w, ps in inv.items():
        for p in ps:
            pos[p] = w
    return " ".join(pos[i] for i in sorted(pos))


def norm(w, source):
    loc = w.get("primary_location") or {}
    src = (loc.get("source") or {}).get("display_name") or ""
    return {
        "id": w["id"],
        "doi": w.get("doi"),
        "title": w.get("title") or "",
        "year": w.get("publication_year"),
        "venue": src,
        "cites": w.get("cited_by_count", 0),
        "type": w.get("type"),
        "abstract": abstract(w.get("abstract_inverted_index")),
        "found_by": [source],
        "refs": w.get("referenced_works") or [],
    }


works = {}


def add(w, source):
    n = norm(w, source)
    if n["id"] in works:
        works[n["id"]]["found_by"].append(source)
    else:
        works[n["id"]] = n


def paged(params, source, max_pages=2):
    cursor = "*"
    for _ in range(max_pages):
        d = get({**params, "per-page": 200, "cursor": cursor, "select": SELECT})
        for w in d.get("results", []):
            add(w, source)
        cursor = (d.get("meta") or {}).get("next_cursor")
        if not cursor:
            break


for q in QUERIES:
    paged({"search": q, "filter": "publication_year:>2018"}, f"q:{q}", max_pages=1)
    print(f"{q!r}: total {len(works)}", flush=True)

seed_ids = {}
for name, title in SEEDS.items():
    d = get({"search": title, "per-page": 3, "select": SELECT})
    if d["results"]:
        w = d["results"][0]
        seed_ids[name] = w["id"]
        add(w, f"seed:{name}")
        print(
            f"seed {name}: {w['title']} ({w['publication_year']}) cites={w['cited_by_count']}",
            flush=True,
        )

for name, wid in seed_ids.items():
    if name == "Sentence-BERT":
        # too many citers; restrict to hardware-ish ones
        paged(
            {"filter": f"cites:{wid.split('/')[-1]}", "search": "FPGA OR accelerator OR hardware"},
            f"cites:{name}",
            2,
        )
    else:
        paged({"filter": f"cites:{wid.split('/')[-1]}"}, f"cites:{name}", 3)
    print(f"citers of {name}: total {len(works)}", flush=True)

(OUT / "seeds.json").write_text(json.dumps(seed_ids, indent=1), encoding="utf-8")
(OUT / "works.json").write_text(
    json.dumps(list(works.values()), ensure_ascii=False), encoding="utf-8"
)
print("done", len(works))
