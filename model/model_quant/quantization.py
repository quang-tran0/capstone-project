from __future__ import annotations

from dataclasses import dataclass

import numpy as np


def limits(bits: int, signed: bool = True) -> tuple[int, int]:
    return (-(1 << (bits - 1)), (1 << (bits - 1)) - 1) if signed else (0, (1 << bits) - 1)


def saturate(values: np.ndarray, bits: int, signed: bool = True) -> np.ndarray:
    lo, hi = limits(bits, signed)
    return np.clip(values, lo, hi)


@dataclass(frozen=True)
class QuantizedTensor:
    values: np.ndarray
    scale: float | np.ndarray
    zero_point: int = 0
    bits: int = 8
    signed: bool = True
    axis: int | None = None

    def dequantize(self) -> np.ndarray:
        scale = np.asarray(self.scale)
        if scale.ndim and self.axis is not None:
            shape = [1] * self.values.ndim
            shape[self.axis] = len(scale)
            scale = scale.reshape(shape)
        return (self.values.astype(np.float32) - self.zero_point) * scale


def quantize(
    values: np.ndarray,
    *,
    bits: int = 8,
    scale: float | np.ndarray | None = None,
    signed: bool = True,
    axis: int | None = None,
) -> QuantizedTensor:
    values = np.asarray(values, dtype=np.float32)
    _, hi = limits(bits, signed)
    if scale is None:
        if axis is None:
            scale = max(float(np.max(np.abs(values))), 1e-12) / hi
        else:
            reduce_axes = tuple(i for i in range(values.ndim) if i != axis)
            scale = np.maximum(np.max(np.abs(values), axis=reduce_axes), 1e-12) / hi
    scale_array = np.asarray(scale)
    divisor = scale_array
    if scale_array.ndim and axis is not None:
        shape = [1] * values.ndim
        shape[axis] = len(scale_array)
        divisor = scale_array.reshape(shape)
    q = saturate(np.rint(values / divisor), bits, signed)
    dtype = np.int8 if bits <= 8 and signed else np.int16 if bits <= 16 else np.int32
    return QuantizedTensor(q.astype(dtype), scale, 0, bits, signed, axis)


def fixed_multiplier(real_multiplier: float | np.ndarray, shift: int = 30) -> np.ndarray:
    return np.rint(np.asarray(real_multiplier, dtype=np.float64) * (1 << shift)).astype(np.int64)


def rounded_shift(values: np.ndarray, shift: int) -> np.ndarray:
    values = np.asarray(values, dtype=np.int64)
    if shift <= 0:
        return values << -shift
    offset = 1 << (shift - 1)
    return np.where(values >= 0, (values + offset) >> shift, -((-values + offset) >> shift))


def requantize_int(
    values: np.ndarray,
    real_multiplier: float | np.ndarray,
    *,
    bits: int,
    signed: bool = True,
    multiplier_axis: int = -1,
) -> np.ndarray:
    multiplier = fixed_multiplier(real_multiplier)
    return requantize_with_multiplier(values, multiplier, bits=bits, signed=signed, multiplier_axis=multiplier_axis)


def requantize_with_multiplier(
    values: np.ndarray,
    multiplier_q30: int | np.ndarray,
    *,
    bits: int,
    signed: bool = True,
    multiplier_axis: int = -1,
) -> np.ndarray:
    multiplier = np.asarray(multiplier_q30, dtype=np.int64)
    if multiplier.ndim:
        shape = [1] * values.ndim
        shape[multiplier_axis] = len(multiplier)
        multiplier = multiplier.reshape(shape)
    result = rounded_shift(values.astype(np.int64) * multiplier, 30)
    dtype = np.int8 if bits <= 8 and signed else np.uint16 if not signed and bits <= 16 else np.int16 if bits <= 16 else np.int32
    return saturate(result, bits, signed).astype(dtype)


def requantize(tensor: QuantizedTensor, output_scale: float, bits: int, signed: bool = True) -> QuantizedTensor:
    values = requantize_int(tensor.values, np.asarray(tensor.scale) / output_scale, bits=bits, signed=signed)
    return QuantizedTensor(values, output_scale, 0, bits, signed)


def integer_matmul(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    return np.matmul(a.astype(np.int64), b.astype(np.int64))


def rounded_divide(values: np.ndarray, divisor: int | np.ndarray) -> np.ndarray:
    values = np.asarray(values, dtype=np.int64)
    divisor = np.asarray(divisor, dtype=np.int64)
    half = divisor // 2
    return np.where(values >= 0, (values + half) // divisor, -((-values + half) // divisor))
