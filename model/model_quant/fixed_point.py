from __future__ import annotations

import math

import numpy as np

from .quantization import QuantizedTensor, fixed_multiplier, requantize_with_multiplier, rounded_divide, saturate


class IntegerSoftmax:
    """Max-subtracted exp LUT with Q30 exponentials and Q15 output."""

    def __init__(self, input_scale: float, output_bits: int = 15, cutoff: float = 16.0):
        self.input_scale = input_scale
        self.output_bits = output_bits
        self.cutoff_code = max(1, int(round(cutoff / input_scale)))
        codes = np.arange(self.cutoff_code + 1, dtype=np.float64)
        self.lut = np.rint(np.exp(-codes * input_scale) * (1 << 30)).astype(np.int64)

    def __call__(self, scores: QuantizedTensor, mask: np.ndarray | None = None) -> QuantizedTensor:
        x = scores.values.astype(np.int64)
        if mask is None:
            mask = np.ones(x.shape, dtype=bool)
        else:
            mask = np.broadcast_to(mask.astype(bool), x.shape)
        masked = np.where(mask, x, np.iinfo(np.int64).min)
        row_max = np.max(masked, axis=-1, keepdims=True)
        distance = np.clip(row_max - x, 0, self.cutoff_code)
        exp_q30 = self.lut[distance]
        exp_q30 = np.where(mask & (row_max - x <= self.cutoff_code), exp_q30, 0)
        denominator = np.maximum(np.sum(exp_q30, axis=-1, keepdims=True), 1)
        qmax = (1 << self.output_bits) - 1
        probs = (exp_q30 * qmax + denominator // 2) // denominator
        return QuantizedTensor(probs.astype(np.uint16), 1.0 / qmax, 0, self.output_bits, False)


class IntegerGELU:
    """A fixed integer lookup table generated once when the model is prepared."""

    def __init__(self, input_scale: float, output_scale: float, bits: int):
        self.bits = bits
        self.input_scale = input_scale
        self.output_scale = output_scale
        lo, hi = -(1 << (bits - 1)), (1 << (bits - 1)) - 1
        x = np.arange(lo, hi + 1, dtype=np.float64) * input_scale
        y = 0.5 * x * (1.0 + np.vectorize(math.erf)(x / math.sqrt(2.0)))
        self.lut = saturate(np.rint(y / output_scale), bits).astype(np.int16 if bits > 8 else np.int8)
        self.offset = -lo

    def __call__(self, tensor: QuantizedTensor) -> QuantizedTensor:
        return QuantizedTensor(self.lut[tensor.values.astype(np.int64) + self.offset], self.output_scale, bits=self.bits)


def integer_layer_norm(
    tensor: QuantizedTensor,
    gamma_q12: np.ndarray,
    beta: np.ndarray,
    output_scale: float,
    bits: int,
    epsilon: float,
    *,
    epsilon_codes: int | None = None,
    affine_multiplier_q30: int | None = None,
) -> QuantizedTensor:
    """LayerNorm using integer centering, variance, isqrt, gamma and beta."""
    x = tensor.values.astype(np.int64)
    width = x.shape[-1]
    centered_numerator = x * width - np.sum(x, axis=-1, keepdims=True)
    square_sum = np.sum(centered_numerator * centered_numerator, axis=-1, keepdims=True)
    eps_codes = epsilon_codes if epsilon_codes is not None else int(round(epsilon * width**3 / (float(tensor.scale) ** 2)))
    denominator = np.empty(square_sum.shape, dtype=np.int64)
    for index in np.ndindex(square_sum.shape):
        denominator[index] = max(math.isqrt(int(square_sum[index]) + eps_codes), 1)
    sqrt_width_q15 = math.isqrt(width << 30)
    normalized_q15 = rounded_divide(centered_numerator * sqrt_width_q15, denominator)
    product = normalized_q15 * gamma_q12.astype(np.int64)
    # Gamma and beta may cancel, so keep the affine term wide until after addition.
    affine_multiplier_q30 = (
        int(fixed_multiplier(1.0 / ((1 << 27) * output_scale)))
        if affine_multiplier_q30 is None
        else affine_multiplier_q30
    )
    scaled = requantize_with_multiplier(product, affine_multiplier_q30, bits=32)
    beta_q = np.rint(beta.astype(np.float64) / output_scale).astype(np.int64)
    values = saturate(scaled.astype(np.int64) + beta_q, bits)
    return QuantizedTensor(values.astype(np.int16 if bits > 8 else np.int8), output_scale, bits=bits)


def add_residual(
    a: QuantizedTensor,
    b: QuantizedTensor,
    output_scale: float,
    bits: int,
    multipliers_q30: tuple[int, int] | None = None,
) -> QuantizedTensor:
    multipliers_q30 = multipliers_q30 or (
        int(fixed_multiplier(float(a.scale) / output_scale)),
        int(fixed_multiplier(float(b.scale) / output_scale)),
    )
    aq = requantize_with_multiplier(a.values, multipliers_q30[0], bits=32)
    bq = requantize_with_multiplier(b.values, multipliers_q30[1], bits=32)
    values = saturate(aq.astype(np.int64) + bq.astype(np.int64), bits)
    return QuantizedTensor(values.astype(np.int16 if bits > 8 else np.int8), output_scale, bits=bits)
