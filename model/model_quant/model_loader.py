from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from safetensors import safe_open

from .config import EXPECTED_ARCHITECTURE


def load_model_config(model_path: str | Path) -> dict:
    path = Path(model_path)
    config = json.loads((path / "config.json").read_text(encoding="utf-8"))
    mismatches = [
        f"{key}: expected {expected}, got {config.get(key)}"
        for key, expected in EXPECTED_ARCHITECTURE.items()
        if config.get(key) != expected
    ]
    if config.get("hidden_size", 0) // config.get("num_attention_heads", 1) != 32:
        mismatches.append("head dimension: expected 32")
    pooling = json.loads((path / "1_Pooling" / "config.json").read_text(encoding="utf-8"))
    if pooling.get("word_embedding_dimension") != 384 or not pooling.get("pooling_mode_mean_tokens"):
        mismatches.append("SentenceTransformer pooling must be 384-dimensional masked mean")
    if mismatches:
        raise ValueError("unsupported local model architecture:\n" + "\n".join(mismatches))
    return config


class SafeTensorWeights:
    def __init__(self, model_path: str | Path):
        self.path = Path(model_path) / "model.safetensors"
        if not self.path.is_file():
            raise FileNotFoundError(f"canonical weights not found: {self.path}")
        self._file = safe_open(self.path, framework="pt", device="cpu")

    def numpy(self, name: str) -> np.ndarray:
        return self._file.get_tensor(name).numpy()

    def keys(self) -> list[str]:
        return list(self._file.keys())


def architecture_report(model_path: str | Path) -> dict:
    config = load_model_config(model_path)
    weights = SafeTensorWeights(model_path)
    parameter_count = sum(int(np.prod(weights.numpy(key).shape)) for key in weights.keys() if key != "embeddings.position_ids")
    return {
        "hidden_size": config["hidden_size"],
        "encoder_layers": config["num_hidden_layers"],
        "attention_heads": config["num_attention_heads"],
        "head_dimension": config["hidden_size"] // config["num_attention_heads"],
        "intermediate_size": config["intermediate_size"],
        "sentence_embedding": 384,
        "vocab_size": config["vocab_size"],
        "max_position_embeddings": config["max_position_embeddings"],
        "activation_type": config["hidden_act"],
        "layer_norm_epsilon": config["layer_norm_eps"],
        "parameter_count": parameter_count,
    }
