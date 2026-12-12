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


def tensor_statistics(value: np.ndarray) -> dict[str, float | list[int]]:
    value = np.asarray(value, dtype=np.float32)
    return {
        "shape": list(value.shape),
        "min": float(value.min()),
        "max": float(value.max()),
        "mean": float(value.mean()),
        "std": float(value.std()),
        "p99": float(np.percentile(value, 99)),
        "p99_9": float(np.percentile(value, 99.9)),
        "p99_99_abs": float(np.percentile(np.abs(value), 99.99)),
        "absolute_max": float(np.max(np.abs(value))),
    }


def calibrate(reference: HFReference, sentences: list[str] = TEST_SENTENCES) -> dict:
    _, _, tensors = reference.encode(sentences, capture=True)
    statistics = {name: tensor_statistics(value) for name, value in tensors.items()}
    ranges = {name: max(stats["absolute_max"] * 1.05, 1e-6) for name, stats in statistics.items()}
    # This value is before embedding LayerNorm and is deliberately conservative.
    ranges["embedding_sum"] = 8.0
    return {
        "method": "symmetric absolute-max with 5% headroom",
        "dataset_size": len(sentences),
        "sentences": sentences,
        "ranges": ranges,
        "statistics": statistics,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Calibrate static integer tensor formats")
    parser.add_argument("--model-path", type=Path, default=default_model_path())
    parser.add_argument("--output", type=Path, default=Path("sw/model_quant/outputs/calibration.json"))
    args = parser.parse_args()
    result = calibrate(HFReference(args.model_path))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"calibrated {result['dataset_size']} sentences and {len(result['statistics'])} tensors")
    print(f"saved {args.output}")


if __name__ == "__main__":
    main()
