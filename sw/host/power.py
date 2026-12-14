"""Power of the K26 SOM while the board embeds sentences, from its INA260 sensor.

    python sw/host/power.py <output folder> [--runs-pspl 40] [--runs-arm 4] [--idle-s 20]

The K26 SOM carries a TI INA260 current/voltage/power monitor on the PS I2C1 bus (address
0x40, MIO 24/25), on the supply of the SOM: it covers the Zynq UltraScale+ device, its DDR4 and
the regulators of the SOM, not the carrier card or the fan. This script reads it over JTAG
while the bare-metal runner works, through the same xsdb session that drives the runner, so the
runner needs no change:

  1. the I2C1 controller is used as the PS configuration left it (100 MHz reference); the
     INA260 is only read, its configuration stays at the power-on default (one conversion of
     1.1 ms for current and voltage, no averaging, continuous);
  2. the register pointer of the INA260 is set to the current register once, so each sample is
     one 2-byte read (LSB 1.25 mA); the bus voltage (LSB 1.25 mV) is read before and after each
     mode, and the power register (LSB 10 mW) once as a cross-check;
  3. a mode is "idle" (runner waiting in its mailbox loop: core 0 spins, the PL is configured
     and clocked, no job), "pspl" (embedding of the 128-token sentence with the GEMM jobs on the
     PL) or "arm" (same sentence, GEMM jobs on the A53). For pspl and arm the command is posted
     and the sensor is sampled until the runner acknowledges, so every sample falls inside a
     run; the last sample of each run is dropped (it may come after the end of the run);
  4. energy per sentence = mean power during the runs x the latency measured by the board timer;
     the dynamic part subtracts the idle power.

Writes power_samples.csv (every sample), power_summary.csv and power.json (environment, summary,
checks). Needs the runner and the model on the board (python sw/host/bench.py loads them).
"""

import csv
import json
import statistics
import struct
import sys
import time
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "sw/host"))

from model.golden.config import MODEL_ID, MODEL_PATH  # noqa: E402
from model.golden.gemm_job import gemm_job  # noqa: E402
from model.golden.model import SentenceEmbeddingModel  # noqa: E402
from sw.host.sweep import (  # noqa: E402
    CMD_ADDR,
    CMD_EMBED,
    HIDDEN,
    RESULT_ADDR,
    RESULT_HEAD,
    TIMES,
    board_embed,
    open_board,
    sysmon,
    token_ids,
)
from sw.host.tpu_jtag import (  # noqa: E402
    DATA_END,
    JOB_DATA_ADDR,
    JOB_FMT,
    JOBS_ADDR,
    MAILBOX_ADDR,
    MAX_JOBS,
)
from sw.host.tpu_stream import SubJob, pack_job, unpack_job  # noqa: E402

# GEMM jobs of one MiniLM layer at 128 tokens (M x K x N, batch), as the runner sends them
GEMM_SHAPES = {
    "qkv": (128, 384, 1152, 1),
    "attn_out": (128, 384, 384, 1),
    "ffn_up": (128, 384, 1536, 1),
    "ffn_down": (128, 1536, 384, 1),
    "scores": (128, 32, 128, 12),
    "context": (128, 128, 32, 12),
}

I2C1 = 0xFF030000
INA260 = 0x40
CURRENT_LSB_A = 1.25e-3
VOLTAGE_LSB_V = 1.25e-3
POWER_LSB_W = 10e-3

# Cadence I2C controller of the ZynqMP PS. CR: DIV_A = 2, DIV_B = 14 -> 100 MHz / (22 * 3 * 15)
# = 101 kHz; CLR_FIFO | ACKEN | NEA (7-bit) | MS (master), + HOLD for a write followed by a
# repeated start, + RW for a read. ISR bits: COMP 0, NACK 2, TO 3, ARB_LOST 9.
TCL = r"""
proc i2c_rd {off} { return [lindex [mrd -force -value [expr {0x%(base)X + $off}]] 0] }
proc i2c_wr {off v} { mwr -force [expr {0x%(base)X + $off}] $v }
proc i2c_wait {} {
  for {set i 0} {$i < 5000} {incr i} {
    set s [i2c_rd 0x10]
    if {$s & 0x20D} { return $s }
  }
  error "i2c timeout"
}
proc ina_pointer {reg} {
  i2c_wr 0x10 0x2FF; i2c_wr 0x00 0x8E4E; i2c_wr 0x0C $reg; i2c_wr 0x08 0x%(dev)X
  set s [i2c_wait]; i2c_wr 0x10 0x2FF
  if {$s & 0x4} { error "ina260 nack" }
}
proc ina_read2 {} {
  i2c_wr 0x10 0x2FF; i2c_wr 0x00 0x8E4F; i2c_wr 0x14 2; i2c_wr 0x08 0x%(dev)X
  set s [i2c_wait]
  if {$s & 0x4} { i2c_wr 0x10 0x2FF; error "ina260 nack" }
  set h [i2c_rd 0x0C]; set l [i2c_rd 0x0C]; i2c_wr 0x10 0x2FF
  return [expr {(($h & 0xFF) << 8) | ($l & 0xFF)}]
}
proc ina_reg {reg} { ina_pointer $reg; return [ina_read2] }
proc ina_sample_for {ms} {
  set out {}; set t0 [clock milliseconds]
  while {[set t [expr {[clock milliseconds] - $t0}]] < $ms} { lappend out $t [ina_read2] }
  return $out
}
proc ina_run {cmd seq timeout_ms} {
  set mb 0x%(mb)X
  mwr -force [expr {$mb + 0x3C}] $cmd
  mwr -force [expr {$mb + 0x10}] $seq
  set out {}; set t0 [clock milliseconds]
  while {[mrd -force -value [expr {$mb + 0x14}]] != $seq} {
    lappend out [expr {[clock milliseconds] - $t0}] [ina_read2]
    if {[clock milliseconds] - $t0 > $timeout_ms} { error "runner timeout" }
  }
  return $out
}
"""


def s16(v):
    return v - 0x10000 if v & 0x8000 else v


class Ina260:
    def __init__(self, board):
        self.b = board
        f = board.x.tmp / "ina260.tcl"
        f.write_text(TCL % dict(base=I2C1, dev=INA260, mb=MAILBOX_ADDR), encoding="ascii")
        board.x.run('targets -set -nocase -filter {name =~ "APU*"}')
        board.x.run(f"source {{{f.as_posix()}}}")

    def reg(self, r):
        return int(self.b.x.run(f"ina_reg 0x{r:02X}"))

    def ids(self):
        return self.reg(0xFE), self.reg(0xFF)

    def voltage(self):
        return self.reg(0x02) * VOLTAGE_LSB_V

    def power_reg(self):
        return self.reg(0x03) * POWER_LSB_W

    def point_current(self):
        self.b.x.run("ina_pointer 0x01")

    @staticmethod
    def parse(text):
        v = [int(x) for x in text.split()]
        return [(v[i], s16(v[i + 1]) * CURRENT_LSB_A) for i in range(0, len(v), 2)]

    def sample_for(self, ms):
        return self.parse(self.b.x.run(f"ina_sample_for {ms}", timeout=ms / 1000 + 60))

    def run(self, seq, cmd=CMD_EMBED, timeout_ms=120000):
        return self.parse(
            self.b.x.run(f"ina_run {cmd} {seq} {timeout_ms}", timeout=timeout_ms / 1000 + 60)
        )


def embed_sampled(board, ina, ids, cpu):
    """Posts one embedding and samples the current until the runner acknowledges it."""
    board.write(CMD_ADDR, struct.pack(f"<4I{len(ids)}I", len(ids), 0, 0, cpu, *ids))
    seq = (board.mailbox()["seq"] + 1) & 0xFFFFFFFF
    samples = ina.run(seq)
    board.seq = seq
    board.write32(MAILBOX_ADDR + 0x3C, 0)  # back to CMD_JOBS, as Board.command does
    mb = board.mailbox()
    head_len = struct.calcsize(RESULT_HEAD)
    raw = board.read(RESULT_ADDR, head_len + 4 * HIDDEN)
    head = struct.unpack(RESULT_HEAD, raw[:head_len])
    if mb["failed"] or head[0]:
        raise RuntimeError(f"embed failed: status {head[0]}")
    hz = head[3]
    ms = {n: 1e3 * t / hz for n, t in zip(TIMES, head[4:20])}
    emb = np.frombuffer(raw[head_len:], dtype="<i4").astype(np.int64)
    return samples, ms, emb


def gemm_batch(board, ina, shape, n_jobs, rng):
    """Runs n_jobs identical GEMM jobs back to back on the PL (one stream in DDR, one result
    buffer) and samples the current until the runner acknowledges the batch."""
    m, k, n, batch = shape
    subs = [
        SubJob(
            a=rng.integers(-127, 128, (m, k)),
            b=rng.integers(-127, 128, (k, n)),
            m_row=rng.integers(1, 64, m),
            s_row=np.full(m, 6),
            m_col=rng.integers(1, 128, n),
            n_col=np.full(n, 16),
            bias=rng.integers(-1 << 20, 1 << 20, n),
        )
        for _ in range(batch)
    ]
    job = pack_job(subs)
    want = [gemm_job(s.a, s.b, s.m_row, s.s_row, s.m_col, s.n_col, s.bias)[0] for s in subs]
    # Above the model image (weights at 0x20000000, embeddings, parameters): the area run_one
    # uses, so the sentences measured after the GEMM batches still find their weights.
    in_addr = JOB_DATA_ADDR
    out_addr = (in_addr + len(job.stream) + 63) & ~63
    if out_addr + job.out_len > DATA_END:
        raise ValueError("job does not fit the DDR data window")
    desc = struct.pack(
        JOB_FMT, job.dim_k, job.dim_mt, job.dim_nt, job.batch, in_addr, len(job.stream),
        0, 0, out_addr, job.out_len, 0, 0, 0, 0, 0, 0,
    )  # fmt: skip
    board.write(in_addr, job.stream)
    board.write(JOBS_ADDR, desc * n_jobs)
    board.write32(out_addr, *([0] * ((job.out_len + 3) // 4)))
    seq = (board.wait_ready()["seq"] + 1) & 0xFFFFFFFF
    board.write32(MAILBOX_ADDR + 0x18, n_jobs, JOBS_ADDR)
    samples = ina.run(seq, cmd=0, timeout_ms=600000)
    board.seq = seq
    descs = [struct.unpack(JOB_FMT, board.read(JOBS_ADDR + 64 * i, 64)) for i in range(n_jobs)]
    errs = [d[12] for d in descs if d[12]]
    if errs:
        raise RuntimeError(f"{len(errs)} jobs failed, first error {errs[0]}")
    got = unpack_job(job, board.read(out_addr, job.out_len))
    exact = all(np.array_equal(g, w) for g, w in zip(got, want))
    return samples, descs, exact, job


def main():
    import argparse

    from transformers import AutoTokenizer

    p = argparse.ArgumentParser()
    p.add_argument("out")
    p.add_argument("--runs-pspl", type=int, default=40)
    p.add_argument("--runs-arm", type=int, default=4)
    p.add_argument("--idle-s", type=float, default=20)
    p.add_argument("--tokens", type=int, default=128)
    p.add_argument("--gemm-batches", type=int, default=8, help="batches of each GEMM shape")
    p.add_argument("--gemm-jobs", type=int, default=MAX_JOBS - 1, help="jobs per batch")
    a = p.parse_args()
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)

    tok = AutoTokenizer.from_pretrained(MODEL_ID, local_files_only=True)
    ids = token_ids(tok, a.tokens)
    golden_model = SentenceEmbeddingModel(MODEL_PATH)
    golden = golden_model(np.array([ids]))[0].astype(np.int64)
    board = open_board(golden_model)
    rows, runs, volts, temps, gemm = [], [], {}, [], []
    rng = np.random.default_rng(2026)
    hz = board_embed(board, ids[:8], 0)["hz"]
    try:
        ina = Ina260(board)
        man, die = ina.ids()
        if (man, die) != (0x5449, 0x2270):
            raise SystemExit(f"no INA260 at 0x40 (ids 0x{man:04x} 0x{die:04x})")
        check = dict(voltage_v=ina.voltage(), power_reg_w=ina.power_reg())
        ina.point_current()
        check["current_a"] = statistics.fmean(c for _, c in ina.sample_for(1000))
        print(
            f"INA260 found; idle {check['voltage_v']:.3f} V, power register "
            f"{check['power_reg_w']:.2f} W, V x I {check['voltage_v'] * check['current_a']:.3f} W"
        )

        def mode_voltage(name):
            v = ina.voltage()
            ina.point_current()
            volts.setdefault(name, []).append(v)
            return v

        plan = [("idle_before", None, 1)]
        plan += [(f"gemm_{g}", g, a.gemm_batches) for g in GEMM_SHAPES]
        plan += [
            ("idle_mid", None, 1),
            ("pspl", 0, a.runs_pspl),
            ("arm", 1, a.runs_arm),
            ("idle_after", None, 1),
        ]
        for name, cpu, reps in plan:
            temps.append(dict(phase=f"{name}_start", **sysmon(board)))
            ina.point_current()
            v0 = mode_voltage(name)
            for rep in range(reps):
                if cpu is None:
                    samples, ms, exact = ina.sample_for(int(a.idle_s * 1000)), None, None
                elif isinstance(cpu, str):
                    samples, descs, exact, job = gemm_batch(
                        board, ina, GEMM_SHAPES[cpu], a.gemm_jobs, rng
                    )
                    samples, ms = samples[:-1], None
                    m, k, n, batch = GEMM_SHAPES[cpu]
                    wall_s = (samples[-1][0] - samples[0][0]) / 1e3 if len(samples) > 1 else 0
                    gemm.append(
                        dict(
                            shape=cpu, M=m, K=k, N=n, batch=batch, run=rep, jobs=a.gemm_jobs,
                            ops_per_job=2 * m * k * n * batch,
                            pl_cycles_per_job=statistics.fmean(d[11] for d in descs),
                            job_ms=statistics.fmean(1e3 * d[14] / hz for d in descs),
                            stream_bytes=len(job.stream), sampled_s=wall_s,
                            mean_w=statistics.fmean(c * v0 for _, c in samples),
                            bit_exact=exact,
                        )
                    )  # fmt: skip
                else:
                    samples, ms, emb = embed_sampled(board, ina, ids, cpu)
                    samples = samples[:-1]
                    exact = bool(np.array_equal(emb, golden))
                for t, cur in samples:
                    rows.append(
                        dict(
                            mode=name,
                            run=rep,
                            t_ms=t,
                            current_a=cur,
                            voltage_v=v0,
                            power_w=cur * v0,
                        )
                    )
                runs.append(
                    dict(
                        mode=name,
                        run=rep,
                        samples=len(samples),
                        mean_w=statistics.fmean(c * v0 for _, c in samples),
                        latency_ms=ms["total"] if ms else None,
                        bit_exact=exact,
                    )
                )
                r = runs[-1]
                lat = f"{r['latency_ms']:.2f} ms" if ms else ""
                tag = "" if exact is None else "bit-exact" if exact else "MISMATCH"
                print(
                    f"  {name:11} run {rep:2}: {len(samples):4} samples, "
                    f"{r['mean_w']:.3f} W {lat} {tag}"
                )
            mode_voltage(name)
            temps.append(dict(phase=f"{name}_end", **sysmon(board)))
    finally:
        board.close()

    idle = [r["power_w"] for r in rows if r["mode"].startswith("idle")]
    idle_w = statistics.fmean(idle)
    for g in gemm:
        busy_s = g["job_ms"] / 1e3
        g.update(
            pl_busy_ms=g["pl_cycles_per_job"] / 200e3,
            dynamic_w=g["mean_w"] - idle_w,
            energy_mj_per_job=g["mean_w"] * g["job_ms"],
            dynamic_mj_per_job=(g["mean_w"] - idle_w) * g["job_ms"],
            gops=g["ops_per_job"] / busy_s / 1e9,
            gops_per_w=g["ops_per_job"] / busy_s / 1e9 / g["mean_w"],
            gops_per_dynamic_w=g["ops_per_job"] / busy_s / 1e9 / (g["mean_w"] - idle_w),
        )
        print({k: round(v, 4) if isinstance(v, float) else v for k, v in g.items()})
    summary = []
    for name in dict.fromkeys(r["mode"] for r in rows):
        p_ = [r["power_w"] for r in rows if r["mode"] == name]
        lat = [r["latency_ms"] for r in runs if r["mode"] == name and r["latency_ms"]]
        row = dict(
            mode=name,
            samples=len(p_),
            mean_w=statistics.fmean(p_),
            std_w=statistics.pstdev(p_),
            p10_w=float(np.percentile(p_, 10)),
            p90_w=float(np.percentile(p_, 90)),
            voltage_v=statistics.fmean(volts[name]),
        )
        if lat:
            lat_ms = statistics.fmean(lat)
            row.update(
                latency_ms=lat_ms,
                energy_mj=row["mean_w"] * lat_ms,
                dynamic_mj=(row["mean_w"] - idle_w) * lat_ms,
                sentences_per_j=1000 / (row["mean_w"] * lat_ms),
            )
        summary.append(row)
        print(name, {k: round(v, 4) if isinstance(v, float) else v for k, v in row.items()})

    def write(path, data):
        keys = list(dict.fromkeys(k for r in data for k in r))
        with open(path, "w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, keys, restval="")
            w.writeheader()
            w.writerows(data)

    write(out / "power_samples.csv", rows)
    write(out / "power_summary.csv", summary)
    write(out / "power_runs.csv", runs)
    write(out / "power_gemm.csv", gemm)
    (out / "power.json").write_text(
        json.dumps(
            dict(
                date=time.strftime("%Y-%m-%d %H:%M %z"),
                sensor="INA260 on the K26 SOM, PS I2C1 0x40",
                tokens=a.tokens,
                idle_w=idle_w,
                check=check,
                summary=summary,
                sysmon=temps,
                timer_hz=hz,
                gemm=gemm,
                all_bit_exact=all(r["bit_exact"] for r in runs if r["bit_exact"] is not None),
                note=__doc__,
            ),
            indent=1,
        ),
        encoding="utf-8",
    )


if __name__ == "__main__":
    main()
