from __future__ import annotations

if __package__ in (None, ""):
    import sys
    from pathlib import Path

    sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

import argparse
import gc
import json
from pathlib import Path

import numpy as np

from model.model_quant.calibration import calibrate
from model.model_quant.config import SIMILARITY_PAIRS, TEST_SENTENCES, QuantConfig, default_model_path
from model.model_quant.hf_reference import HFReference
from model.model_quant.quantized_model import QuantizedMiniLM


def cosine(a: np.ndarray, b: np.ndarray) -> float:
    denominator = float(np.linalg.norm(a) * np.linalg.norm(b))
    return float(np.sum(a * b) / denominator) if denominator else 1.0


def metrics(reference: np.ndarray, quantized: np.ndarray) -> dict:
    difference = quantized.astype(np.float64) - reference.astype(np.float64)
    return {
        "shape": list(reference.shape),
        "reference_min": float(reference.min()),
        "reference_max": float(reference.max()),
        "quantized_min": float(quantized.min()),
        "quantized_max": float(quantized.max()),
        "max_absolute_error": float(np.max(np.abs(difference))),
        "mean_absolute_error": float(np.mean(np.abs(difference))),
        "rmse": float(np.sqrt(np.mean(difference * difference))),
        "relative_error": float(np.mean(np.abs(difference)) / max(np.mean(np.abs(reference)), 1e-12)),
        "cosine_similarity": cosine(reference.ravel(), quantized.ravel()),
        "reference_l2_norm": float(np.linalg.norm(reference)),
        "quantized_l2_norm": float(np.linalg.norm(quantized)),
    }


def evaluate(
    model_path: Path,
    reference_embedding: np.ndarray,
    reference_tensors: dict[str, np.ndarray],
    tokens,
    config: QuantConfig,
    capture: bool,
) -> dict:
    model = QuantizedMiniLM(model_path, config)
    output, quant_tensors = model.forward(
        tokens["input_ids"], tokens["attention_mask"], tokens.get("token_type_ids"), capture=capture
    )
    quant_embedding = output.dequantize()
    result = {"configuration": config.name, "final_embedding": metrics(reference_embedding, quant_embedding)}
    result["semantic_similarity"] = []
    for left, right in SIMILARITY_PAIRS:
        hf_cosine = cosine(reference_embedding[left], reference_embedding[right])
        quant_cosine = cosine(quant_embedding[left], quant_embedding[right])
        result["semantic_similarity"].append(
            {
                "pair": [TEST_SENTENCES[left], TEST_SENTENCES[right]],
                "hf_cosine": hf_cosine,
                "quantized_cosine": quant_cosine,
                "absolute_difference": abs(hf_cosine - quant_cosine),
            }
        )
    if capture:
        result["tensors"] = {
            name: metrics(value, quant_tensors[name])
            for name, value in reference_tensors.items()
            if name in quant_tensors and value.shape == quant_tensors[name].shape
        }
        worst_name, worst = max(result["tensors"].items(), key=lambda item: item[1]["rmse"])
        result["worst_tensor_by_rmse"] = {"name": worst_name, **worst}
        previous = result["tensors"].get("embedding_output", {"rmse": 0.0})["rmse"]
        result["error_budget"] = []
        for layer in range(12):
            name = f"layer.{layer}.layer_output"
            accumulated = result["tensors"][name]["rmse"]
            result["error_budget"].append(
                {
                    "operation": name,
                    "error_introduced_rmse_delta": accumulated - previous,
                    "accumulated_rmse": accumulated,
                    "cosine_similarity": result["tensors"][name]["cosine_similarity"],
                }
            )
            previous = accumulated
    del model
    gc.collect()
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description="Compare FP32 Hugging Face and integer MiniLM")
    parser.add_argument("--model-path", type=Path, default=default_model_path())
    parser.add_argument("--calibration", type=Path, default=Path("sw/model_quant/outputs/calibration.json"))
    parser.add_argument("--output", type=Path, default=Path("sw/model_quant/outputs/comparison.json"))
    args = parser.parse_args()
    reference = HFReference(args.model_path)
    if args.calibration.exists():
        calibration = json.loads(args.calibration.read_text(encoding="utf-8"))
    else:
        calibration = calibrate(reference)
        args.calibration.parent.mkdir(parents=True, exist_ok=True)
        args.calibration.write_text(json.dumps(calibration, indent=2, ensure_ascii=False), encoding="utf-8")
    reference_embedding, tokens, reference_tensors = reference.encode(TEST_SENTENCES, capture=True)
    results = []
    for preset in ("w8a8", "w8a16"):
        config = QuantConfig.preset(preset)
        config.ranges = calibration["ranges"]
        results.append(evaluate(args.model_path, reference_embedding, reference_tensors, tokens, config, preset == "w8a16"))
        if preset == "w8a16":
            config.save(args.output.parent / "quant_config.json")
    report = {
        "calibration_dataset_size": calibration["dataset_size"],
        "results": results,
        "best_configuration": max(results, key=lambda x: x["final_embedding"]["cosine_similarity"])["configuration"],
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    for result in results:
        final = result["final_embedding"]
        print(
            f"{result['configuration']}: cosine={final['cosine_similarity']:.8f} "
            f"MAE={final['mean_absolute_error']:.8f} RMSE={final['rmse']:.8f} "
            f"max={final['max_absolute_error']:.8f}"
        )
    print(f"best configuration: {report['best_configuration']}")
    print(f"saved {args.output}")


if __name__ == "__main__":
    main()
