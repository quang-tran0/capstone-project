"""Ablation: the benchmarks of accuracy.py with per-tensor scales in the golden model.

    python sw/host/accuracy_per_tensor.py <output folder> [--workers 4] [--limit N]

Runs sw/host/accuracy.py unchanged, except that every golden-model worker first replaces the
quantizers of the matrix-multiply operands with per-tensor versions:

  - Linear weights (Q, K, V, attention output, FFN1, FFN2): one scale for the whole matrix
    instead of one per output channel;
  - activations, Q, K and V: one scale for the whole tensor of the sentence instead of one per
    token (or per channel for V).

The embedding tables keep one scale per row (they are lookups, not matrix-multiply operands),
and everything else (softmax, LayerNorm, GELU, rescale) is the golden model unchanged. The
model/golden sources are not modified: the patch exists only inside this script's workers.

In the output, the engine named "golden" is this per-tensor variant; fp32, torch_int8 and
ort_int8 are recomputed exactly as in accuracy.py. The purpose is to measure how much of the
accuracy of the design comes from its per-token and per-channel scales.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

import accuracy  # noqa: E402

_original_init = accuracy._golden_init


def _patch_per_tensor():
    from model.golden.layers import linear, self_attention
    from model.golden.utils import int_quantize as iq

    def quantize_per_tensor(x, axis=-1, scale_format=iq.SCALE_FORMAT, code_bits=iq.CODE_BITS):
        """iq.quantize with the peak taken over the whole tensor (axis is ignored)."""
        limit = iq.code_max(code_bits)
        peak = abs(x).max(axis=None, keepdims=True)
        scale = scale_format.from_peak(peak, limit)
        recip = iq.reciprocal_m_lut(scale_format.m_bits)[scale.m]
        codes = (x * recip).round_shift(iq.RECIP_M_BITS + x.frac - scale.n, frac=0)
        return iq.QTensor(codes.clip(-limit, limit).resize(code_bits), scale)

    def quantize_weight_per_tensor(weight, axis=0, **kwargs):
        return iq.quantize_weight(weight, axis=None, **kwargs)

    linear.quantize = quantize_per_tensor
    linear.quantize_weight = quantize_weight_per_tensor
    self_attention.quantize = quantize_per_tensor


def _golden_init_per_tensor():
    _patch_per_tensor()
    _original_init()


accuracy._golden_init = _golden_init_per_tensor

if __name__ == "__main__":
    accuracy.__doc__ = __doc__ + "\n--- accuracy.py ---\n" + (accuracy.__doc__ or "")
    accuracy.main()
