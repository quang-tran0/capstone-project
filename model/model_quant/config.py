from __future__ import annotations

import json
import os
from dataclasses import asdict, dataclass, field
from pathlib import Path

EXPECTED_ARCHITECTURE = {
    "hidden_size": 384,
    "num_hidden_layers": 12,
    "num_attention_heads": 12,
    "intermediate_size": 1536,
}


def default_model_path() -> Path:
    return Path(os.environ.get("MINILM_MODEL_PATH", "models/paraphrase-multilingual-MiniLM-L12-v2"))


@dataclass
class QuantConfig:
    """Static formats used by the integer inference graph."""

    name: str = "w8a16"
    weight_bits: int = 8
    activation_bits: int = 16
    accumulator_bits: int = 64
    probability_bits: int = 15
    layernorm_bits: int = 15
    gelu_lut: bool = True
    ranges: dict[str, float] = field(default_factory=dict)

    @property
    def qmax(self) -> int:
        return (1 << (self.activation_bits - 1)) - 1

    def scale(self, name: str, fallback_range: float) -> float:
        value = self.ranges.get(name, self.ranges.get(name.rsplit(".", 1)[-1], fallback_range))
        return max(float(value), 1e-12) / self.qmax

    @classmethod
    def preset(cls, name: str) -> "QuantConfig":
        if name == "w8a8":
            return cls(name=name, activation_bits=8, accumulator_bits=32)
        if name == "w8a16":
            return cls(name=name, activation_bits=16, accumulator_bits=64)
        raise ValueError(f"unknown quantization preset: {name}")

    @classmethod
    def load(cls, path: str | Path, preset: str = "w8a16") -> "QuantConfig":
        data = json.loads(Path(path).read_text(encoding="utf-8"))
        cfg = cls.preset(preset)
        cfg.ranges = data.get("ranges", data)
        return cfg

    def save(self, path: str | Path) -> None:
        path = Path(path)
        path.parent.mkdir(parents=True, exist_ok=True)
        payload = asdict(self) | {
            "weight_quantization": "signed symmetric per-output-channel",
            "activation_quantization": "signed symmetric per-tensor static",
            "softmax": f"exp LUT, unsigned Q{self.probability_bits}",
            "layernorm": f"integer variance/isqrt, normalized Q{self.layernorm_bits}",
            "gelu": "integer lookup table",
            "pooling": "int64 sum and rounded integer division",
            "tensors": {
                name: {
                    "bit_width": self.activation_bits,
                    "signed": True,
                    "zero_point": 0,
                    "scale": float(value) / self.qmax,
                    "granularity": "per-tensor",
                    "accumulator_width": self.accumulator_bits,
                }
                for name, value in self.ranges.items()
            },
        }
        path.write_text(json.dumps(payload, indent=2), encoding="utf-8")


TEST_SENTENCES = [
    "Xin chào thế giới",
    "Tôi đang thực hiện đồ án thiết kế vi mạch cho mô hình Transformer.",
    "Thiết kế phần cứng cho mô hình học máy.",
    "Machine learning hardware accelerator.",
    "Con mèo đang nằm trên ghế.",
    "A cat is lying on the chair.",
    "Hôm nay trời rất đẹp.",
    "The processor performs matrix multiplication.",
    "Modern transformer accelerators reduce memory traffic by reusing weights and intermediate activations across parallel arithmetic units.",
]

SIMILARITY_PAIRS = [(4, 5), (6, 7)]
