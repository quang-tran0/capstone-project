import numpy as np
import pytest

from model.model_quant.quantization import (
    QuantizedTensor,
    integer_matmul,
    quantize,
    requantize,
    saturate,
)


pytestmark = pytest.mark.functional


def test_quantize_dequantize_and_metadata():
    source = np.array([-1.0, -0.25, 0.5, 1.0], dtype=np.float32)
    tensor = quantize(source, bits=8, scale=1 / 127)
    assert isinstance(tensor, QuantizedTensor)
    assert tensor.bits == 8 and tensor.zero_point == 0 and tensor.signed
    np.testing.assert_allclose(tensor.dequantize(), source, atol=1 / 127)


def test_saturation():
    np.testing.assert_array_equal(saturate(np.array([-999, -128, 127, 999]), 8), [-128, -128, 127, 127])


def test_requantization():
    source = QuantizedTensor(np.array([-100, 40, 100], dtype=np.int16), 0.01, bits=16)
    result = requantize(source, 0.02, 8)
    np.testing.assert_array_equal(result.values, [-50, 20, 50])


def test_integer_matmul_and_bias():
    x = np.array([[1, -2]], dtype=np.int8)
    weight = np.array([[3, 4], [-5, 6]], dtype=np.int8)
    bias = np.array([7, -3], dtype=np.int32)
    np.testing.assert_array_equal(integer_matmul(x, weight.T) + bias, [[2, -20]])
