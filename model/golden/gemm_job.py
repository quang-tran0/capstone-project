"""Reference of the PL GEMM job (docs/hw/02 - Architecture.md, section "The GEMM Job").

    C[i, j] = rshift(sum_k A[i, k] * B[k, j] * m_row[i] * m_col[j], s_row[i] + n_col[j]) + bias[j]

rshift(v, s) rounds half up: (v + 2**(s-1)) >> s for s > 0 and v << -s for s <= 0,
exactly like Fixed.round_shift. A and B are INT8 codes. Every matrix product of an
encoder layer is this one job with different fields; the *_fields helpers build
them from the golden model's scales, and check_gemm_job.py proves that the job
reproduces the model bit for bit.
"""

import numpy as np

from .hwtypes import QTensor, Scale
from .layers.self_attention import INV_SQRT_HEAD_DIM
from .utils.fixed import FRAC_BITS, WIDE_BITS

# Field widths of the job (spec, Table "Data formats" / stream format).
M_ROW_BITS = 20  # unsigned
S_ROW_BITS = 7  # signed
M_COL_BITS = 7  # unsigned
N_COL_BITS = 5  # unsigned
BIAS_BITS = WIDE_BITS
CODE_MIN, CODE_MAX = -128, 127


def _check_range(name, value, low, high):
    value = np.asarray(value)
    if value.size and (value.min() < low or value.max() > high):
        raise OverflowError(f"{name} out of range [{low}, {high}]: [{value.min()}, {value.max()}]")


def gemm_job(a, b, m_row, s_row, m_col, n_col, bias=None):
    """One GEMM job on raw integers.

    a: (M, K) INT8 codes; b: (K, N) INT8 codes; m_row, s_row: (M,);
    m_col, n_col, bias: (N,). Returns (c, overflow): c as int64 Q.16 values and a
    boolean (M, N) array set where c does not fit 32 signed bits.
    """
    a = np.asarray(a, dtype=np.int64)
    b = np.asarray(b, dtype=np.int64)
    m_row = np.asarray(m_row, dtype=np.int64).reshape(-1)
    s_row = np.asarray(s_row, dtype=np.int64).reshape(-1)
    m_col = np.asarray(m_col, dtype=np.int64).reshape(-1)
    n_col = np.asarray(n_col, dtype=np.int64).reshape(-1)
    bias = (
        np.zeros(b.shape[1], dtype=np.int64)
        if bias is None
        else np.asarray(bias, dtype=np.int64).reshape(-1)
    )
    if a.ndim != 2 or b.ndim != 2 or a.shape[1] != b.shape[0]:
        raise ValueError(f"bad shapes A {a.shape}, B {b.shape}")
    if m_row.shape != (a.shape[0],) or s_row.shape != (a.shape[0],):
        raise ValueError("row fields must have one value per row of A")
    if m_col.shape != (b.shape[1],) or n_col.shape != (b.shape[1],) or bias.shape != (b.shape[1],):
        raise ValueError("column fields must have one value per column of B")

    _check_range("A", a, CODE_MIN, CODE_MAX)
    _check_range("B", b, CODE_MIN, CODE_MAX)
    _check_range("m_row", m_row, 0, (1 << M_ROW_BITS) - 1)
    _check_range("s_row", s_row, -(1 << (S_ROW_BITS - 1)), (1 << (S_ROW_BITS - 1)) - 1)
    _check_range("m_col", m_col, 0, (1 << M_COL_BITS) - 1)
    _check_range("n_col", n_col, 0, (1 << N_COL_BITS) - 1)
    _check_range("bias", bias, -(1 << (BIAS_BITS - 1)), (1 << (BIAS_BITS - 1)) - 1)

    acc = a @ b  # array + drain: 32-bit accumulators
    product = acc * (m_row[:, None] * m_col[None, :])
    shift = s_row[:, None] + n_col[None, :]
    right = np.maximum(shift, 0)
    left = np.maximum(-shift, 0)
    half = np.where(right > 0, np.int64(1) << np.maximum(right - 1, 0), 0)
    # A left shift of a large product cannot fit 32 bits; mark it before int64 wraps.
    too_big = (left > 0) & (np.abs(product) >= (np.int64(1) << np.maximum(62 - left, 0)))
    c = (((np.where(too_big, 0, product) + half) >> right) << left) + bias[None, :]

    limit = 1 << (WIDE_BITS - 1)
    overflow = too_big | (c < -limit) | (c >= limit)
    return c, overflow


def _raw(scale_field):
    return np.asarray(scale_field.raw, dtype=np.int64)


def linear_fields(x: QTensor, weight: QTensor, bias):
    """Q/K/V, attention dense, FFN dense1/dense2: m_row = m_x, s_row = n_x - 16."""
    return dict(
        m_row=_raw(x.scale.m),
        s_row=_raw(x.scale.n) - FRAC_BITS,
        m_col=_raw(weight.scale.m),
        n_col=_raw(weight.scale.n),
        bias=bias.raw,
    )


def score_fields(q_scale: Scale, k_scale: Scale):
    """Scores of one head: 1/sqrt(32) = 5793 * 2**-15 folded into the row fields."""
    inv_m, inv_n = int(INV_SQRT_HEAD_DIM.m.raw), int(INV_SQRT_HEAD_DIM.n.raw)
    return dict(
        m_row=_raw(q_scale.m) * inv_m,
        s_row=_raw(q_scale.n) + inv_n - FRAC_BITS,
        m_col=_raw(k_scale.m),
        n_col=_raw(k_scale.n),
        bias=None,
    )


def context_fields(inverse_total: Scale, v_scale: Scale):
    """Context of one head: row = 1/(127 E) mantissa, column = V channel scale."""
    return dict(
        m_row=_raw(inverse_total.m),
        s_row=_raw(inverse_total.n) - FRAC_BITS,
        m_col=_raw(v_scale.m),
        n_col=_raw(v_scale.n),
        bias=None,
    )
