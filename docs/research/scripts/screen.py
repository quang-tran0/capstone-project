import csv
import json
import re
import sys
from pathlib import Path

out = Path(sys.argv[1])
W = json.loads((out / "works.json").read_text(encoding="utf-8"))
R = lambda p: re.compile(p, re.I)
FPGA = R(
    r"\bfpgas?\b|field[- ]programmable|xilinx|zynq|alveo|versal|kv260|ultrascale|\bvu9p\b|zcu10[24]"
)
TRF = R(r"transformer|\bbert\b|attention|language model|\bnlp\b|\bllms?\b|encoder")
tags = {
    "bert": R(r"\bbert|roberta|distilbert|tinybert|mobilebert|minilm|albert\b"),
    "embed": R(
        r"sentence embedding|sentence-bert|sbert|semantic search|retrieval|\brag\b|text embedding|dense retriev"
    ),
    "int": R(r"integer[- ]only|int8|8-bit|quantiz|fixed[- ]point"),
    "nonlin": R(r"softmax|layer ?norm|gelu|nonlinear|non-linear"),
    "edge": R(r"\bedge\b|embedded|kv260|zcu10|low[- ]power|energy[- ]efficien|zynq"),
    "systolic": R(r"systolic"),
    "vit": R(r"vision transformer|\bvit\b|swin|deit"),
    "llm": R(r"\bllms?\b|large language|gpt|llama|decoder"),
    "multiling": R(r"multilingual|cross-lingual|vietnamese"),
}
keep = []
for w in W:
    t = (w["title"] or "") + " . " + (w["abstract"] or "")
    if not (FPGA.search(t) and TRF.search(t)):
        continue
    w["tags"] = [k for k, r in tags.items() if r.search(t)]
    keep.append(w)
print("total", len(W), "screened-in", len(keep))
from collections import Counter

print(Counter(tg for w in keep for tg in w["tags"]))
print(Counter(w["year"] for w in keep))
(out / "screened.json").write_text(json.dumps(keep, ensure_ascii=False), encoding="utf-8")
with open(out / "screened.csv", "w", newline="", encoding="utf-8") as f:
    c = csv.writer(f)
    c.writerow(["year", "cites", "title", "venue", "doi", "tags"])
    for w in sorted(keep, key=lambda w: -w["cites"]):
        c.writerow([w["year"], w["cites"], w["title"], w["venue"], w["doi"], ";".join(w["tags"])])
