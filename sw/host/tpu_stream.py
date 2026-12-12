"""Stream format of a GEMM job (docs/hw/02 - Architecture.md, "Stream Format"), in NumPy.

pack_job builds the input stream of one job (BATCH sub-jobs: ROW packets then COL packets
per sub-job); unpack_job turns the output stream back into the C matrices. Rows and
columns are padded to multiples of 16 with zero codes and zero fields, as on the PL.
"""

from dataclasses import dataclass

import numpy as np

TILE = 16
OUT_ROW_BYTES = 64          # 16 int32 results


@dataclass
class SubJob:
    """One sub-job: C = rshift(A @ B * m_row * m_col, s_row + n_col) + bias."""
    a: np.ndarray           # (M, K) INT8 codes
    b: np.ndarray           # (K, N) INT8 codes
    m_row: np.ndarray       # (M,) 20-bit unsigned
    s_row: np.ndarray       # (M,) 7-bit signed
    m_col: np.ndarray       # (N,) 7-bit unsigned
    n_col: np.ndarray       # (N,) 5-bit unsigned
    bias: np.ndarray | None = None   # (N,) int32 Q.16


def tiles(v):
    return -(-v // TILE)


def _pad(v, length, dtype):
    out = np.zeros(length, dtype=dtype)
    v = np.asarray(v).reshape(-1)
    out[:v.size] = v
    return out


def _row_packets(s: SubJob, mt):
    a = np.asarray(s.a, dtype=np.int64)
    m, k = a.shape
    ap = np.zeros((mt * TILE, k), dtype=np.int8)
    ap[:m] = a
    m_row = _pad(s.m_row, mt * TILE, np.int64)
    s_row = _pad(s.s_row, mt * TILE, np.int64)
    header = (((s_row & 0x7F) << 20) | (m_row & 0xFFFFF)).astype("<u4")
    parts = []
    for rt in range(mt):
        parts.append(header[rt * TILE:(rt + 1) * TILE].tobytes())
        parts.append(np.ascontiguousarray(ap[rt * TILE:(rt + 1) * TILE].T).tobytes())
    return parts


def _col_packets(s: SubJob, nt):
    b = np.asarray(s.b, dtype=np.int64)
    k, n = b.shape
    bp = np.zeros((k, nt * TILE), dtype=np.int8)
    bp[:, :n] = b
    m_col = _pad(s.m_col, nt * TILE, np.int64)
    n_col = _pad(s.n_col, nt * TILE, np.int64)
    bias = _pad(0 if s.bias is None else s.bias, nt * TILE, np.int64)
    scale = (((n_col & 0x1F) << 7) | (m_col & 0x7F)).astype("<u2")
    bias = (bias & 0xFFFFFFFF).astype("<u4")
    parts = []
    for ct in range(nt):
        cols = slice(ct * TILE, (ct + 1) * TILE)
        parts += [scale[cols].tobytes(), bias[cols].tobytes(),
                  np.ascontiguousarray(bp[:, cols]).tobytes()]
    return parts


def check_fields(s: SubJob):
    m, k = np.shape(s.a)
    k2, n = np.shape(s.b)
    if k != k2:
        raise ValueError(f"A {np.shape(s.a)} and B {np.shape(s.b)} do not chain")
    for name, v, lo, hi in (("A", s.a, -128, 127), ("B", s.b, -128, 127),
                            ("m_row", s.m_row, 0, (1 << 20) - 1), ("s_row", s.s_row, -64, 63),
                            ("m_col", s.m_col, 0, 127), ("n_col", s.n_col, 0, 31)):
        v = np.asarray(v)
        if v.size and (v.min() < lo or v.max() > hi):
            raise OverflowError(f"{name} out of range [{lo}, {hi}]")
    return m, k, n


@dataclass
class PackedJob:
    dim_k: int
    dim_mt: int
    dim_nt: int
    batch: int
    stream: bytes           # input stream, one MM2S transfer
    shapes: list            # (M, N) of every sub-job

    @property
    def out_len(self):
        return self.batch * self.dim_mt * self.dim_nt * TILE * OUT_ROW_BYTES


def pack_job(subjobs):
    """All sub-jobs must share K, MT and NT (batched score / context jobs)."""
    shapes = [check_fields(s) for s in subjobs]
    ks = {k for _, k, _ in shapes}
    mts = {tiles(m) for m, _, _ in shapes}
    nts = {tiles(n) for _, _, n in shapes}
    if len(ks) != 1 or len(mts) != 1 or len(nts) != 1:
        raise ValueError("sub-jobs of one job must have the same K, MT and NT")
    k, mt, nt = ks.pop(), mts.pop(), nts.pop()
    parts = []
    for s in subjobs:
        parts += _row_packets(s, mt) + _col_packets(s, nt)
    return PackedJob(k, mt, nt, len(subjobs), b"".join(parts), [(m, n) for m, _, n in shapes])


def unpack_job(job: PackedJob, out: bytes):
    """Output stream -> list of C matrices (int64), padding dropped."""
    mt, nt = job.dim_mt, job.dim_nt
    v = np.frombuffer(out[:job.out_len], dtype="<i4").astype(np.int64)
    v = v.reshape(job.batch, nt, mt, TILE, TILE)            # sub-job, ct, rt, row, col
    result = []
    for s, (m, n) in enumerate(job.shapes):
        c = v[s].transpose(1, 2, 0, 3).reshape(mt * TILE, nt * TILE)
        result.append(c[:m, :n])
    return result
