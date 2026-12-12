"""Integer reference model for multilingual MiniLM."""

from .config import QuantConfig
from .quantization import QuantizedTensor

__all__ = ["QuantConfig", "QuantizedTensor"]
