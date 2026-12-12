import json
import sys
import time
import urllib.parse
import urllib.request

sys.path.insert(0, ".")
from pathlib import Path

out = Path(sys.argv[1])
works = {w["id"]: w for w in json.loads((out / "works.json").read_text(encoding="utf-8"))}
seeds = json.loads((out / "seeds.json").read_text(encoding="utf-8"))
UA = {"User-Agent": "literature-review-script/1.0"}
SELECT = "id,doi,title,publication_year,primary_location,cited_by_count,abstract_inverted_index,type,referenced_works"


def get(p):
    url = "https://api.openalex.org/works?" + urllib.parse.urlencode(p)
    for a in range(4):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=60) as r:
                return json.load(r)
        except Exception as e:
            err = e
            time.sleep(5 * (a + 1))
    print("FAIL", err, url)
    return {"results": []}


def ab(inv):
    if not inv:
        return ""
    pos = {p: w for w, ps in inv.items() for p in ps}
    return " ".join(pos[i] for i in sorted(pos))


n0 = len(works)
for name in [
    "I-BERT",
    "FTRANS",
    "A3",
    "SpAtten",
    "Sentence-BERT",
    "FQ-BERT",
    "ViTAccel-Auto",
    "KV260-2025",
]:
    wid = seeds[name].split("/")[-1]
    for page in range(1, 6):
        d = get(
            {
                "filter": f"cites:{wid}",
                "search": "FPGA",
                "per-page": 100,
                "page": page,
                "select": SELECT,
            }
        )
        res = d.get("results", [])
        for w in res:
            if w["id"] in works:
                works[w["id"]]["found_by"].append(f"cites:{name}")
                continue
            loc = w.get("primary_location") or {}
            works[w["id"]] = {
                "id": w["id"],
                "doi": w.get("doi"),
                "title": w.get("title") or "",
                "year": w.get("publication_year"),
                "venue": ((loc.get("source") or {}).get("display_name") or ""),
                "cites": w.get("cited_by_count", 0),
                "type": w.get("type"),
                "abstract": ab(w.get("abstract_inverted_index")),
                "found_by": [f"cites:{name}"],
                "refs": w.get("referenced_works") or [],
            }
        if len(res) < 100:
            break
    print(name, len(works), flush=True)
(out / "works.json").write_text(
    json.dumps(list(works.values()), ensure_ascii=False), encoding="utf-8"
)
print("added", len(works) - n0)
