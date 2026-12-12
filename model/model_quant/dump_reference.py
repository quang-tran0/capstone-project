from __future__ import annotations

if __package__ in (None, ""):
    import sys
    from pathlib import Path

    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

import argparse
import json
from pathlib import Path

import numpy as np

from model.model_quant.config import TEST_SENTENCES, default_model_path
from model.model_quant.hf_reference import HFReference
from model.model_quant.model_loader import architecture_report


def filename(name: str) -> str:
    parts = name.split(".")
    if len(parts) > 2 and parts[0] == "layer":
        return f"layer_{int(parts[1]):02d}_{'_'.join(parts[2:])}.npy"
    return name.replace(".", "_") + ".npy"


def main() -> None:
    parser = argparse.ArgumentParser(description="Dump deterministic FP32 reference tensors")
    parser.add_argument("--model-path", type=Path, default=default_model_path())
    parser.add_argument("--output", type=Path, default=Path("sw/model_quant/outputs/reference_case_000"))
    parser.add_argument("--sentence", default=TEST_SENTENCES[0])
    args = parser.parse_args()
    reference = HFReference(args.model_path)
    _, tokens, tensors = reference.encode([args.sentence], capture=True)
    args.output.mkdir(parents=True, exist_ok=True)
    for name in ("input_ids", "attention_mask", "token_type_ids"):
        if name in tokens:
            np.save(args.output / f"{name}.npy", tokens[name].cpu().numpy())
    for name, value in tensors.items():
        np.save(args.output / filename(name), value)
    metadata = {"sentence": args.sentence, "architecture": architecture_report(args.model_path), "tensors": sorted(tensors)}
    (args.output / "metadata.json").write_text(json.dumps(metadata, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"saved {len(tensors)} tensors to {args.output}")


if __name__ == "__main__":
    main()
