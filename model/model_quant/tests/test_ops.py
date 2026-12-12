import math

import numpy as np
import pytest

from model.model_quant.fixed_point import IntegerGELU, IntegerSoftmax, integer_layer_norm
from model.model_quant.quantization import QuantizedTensor, quantize


pytestmark = pytest.mark.functional


def test_integer_softmax_and_mask():
    scale = 1 / 64
    values = np.rint(np.array([[[[1.0, 0.0, -1.0]]]]) / scale).astype(np.int16)
    mask = np.array([[[[1, 1, 0]]]], dtype=bool)
    result = IntegerSoftmax(scale)(QuantizedTensor(values, scale, bits=16), mask).dequantize()
    expected = np.array([math.e / (math.e + 1), 1 / (math.e + 1), 0])
    np.testing.assert_allclose(result.ravel(), expected, atol=2e-4)


def test_integer_layernorm():
    rng = np.random.default_rng(4)
    source = rng.normal(size=(2, 3, 384)).astype(np.float32)
    gamma = rng.uniform(0.4, 1.5, size=384).astype(np.float32)
    beta = rng.normal(0, 0.1, size=384).astype(np.float32)
    tensor = quantize(source, bits=16, scale=5 / 32767)
    result = integer_layer_norm(tensor, np.rint(gamma * (1 << 12)).astype(np.int16), beta, 5 / 32767, 16, 1e-12)
    expected = (source - source.mean(-1, keepdims=True)) / np.sqrt(source.var(-1, keepdims=True) + 1e-12)
    expected = expected * gamma + beta
    np.testing.assert_allclose(result.dequantize(), expected, atol=1.5e-3)


def test_integer_gelu():
    scale = 8 / 32767
    source = np.linspace(-5, 5, 101, dtype=np.float32)
    tensor = quantize(source, bits=16, scale=scale)
    result = IntegerGELU(scale, scale, 16)(tensor).dequantize()
    expected = 0.5 * source * (1 + np.vectorize(math.erf)(source / math.sqrt(2)))
    np.testing.assert_allclose(result, expected, atol=2 * scale)
