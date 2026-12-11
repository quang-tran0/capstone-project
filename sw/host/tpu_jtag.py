"""Drive the KV260 TPU runner (sw/src/main.c) from the host over JTAG with xsdb.

One xsdb process is kept open and fed Tcl through a pipe. Memory goes through the APU
target (AXI access to DDR, the runner keeps running). The job layout in DDR:

    JOBS_ADDR   struct job_desc[n]   (sw/include/gemm_job.h, 64 bytes each)
    DATA_ADDR   input streams, then result buffers, each 64-byte aligned

The runner is told to run them through the mailbox (sw/include/mailbox.h).
"""

import os
import struct
import subprocess
import tempfile
import time
from pathlib import Path

SW_DIR = Path(__file__).resolve().parents[1]
XILINX_ROOT = Path(os.environ.get("XILINX_ROOT", Path.home() / "Source/2025.1"))
XSDB = XILINX_ROOT / "Vivado/bin/xsdb"

MAILBOX_ADDR = 0x10800000
JOBS_ADDR = 0x10810000
MAX_JOBS = 1024
LOG_ADDR = 0x10C00000
LOG_SIZE = 0x00100000
DATA_ADDR = 0x20000000
DATA_END = 0x60000000
MAILBOX_MAGIC = 0x31555054

JOB_FMT = "<16I"            # struct job_desc
JOB_ERRORS = ["ok", "bad args", "MM2S", "S2MM", "DONE timeout", "PROTO_ERR", "short output"]
_MARK = "@@XSDB_DONE@@"


class XsdbError(RuntimeError):
    pass


class Xsdb:
    def __init__(self, xsdb=XSDB, verbose=False):
        self.verbose = verbose
        self.proc = subprocess.Popen([str(xsdb), "-interactive"], stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                     text=True, bufsize=1)
        self.tmp = Path(tempfile.mkdtemp(prefix="tpu_jtag_"))

    def run(self, tcl, timeout=600):
        """Runs Tcl; returns its output. Errors raise XsdbError."""
        script = (f"if {{[catch {{{tcl}}} _r]}} {{ puts \"@@ERR@@ $_r\" }} "
                  f"else {{ puts \"@@OK@@ $_r\" }}; puts {_MARK}\n")
        self.proc.stdin.write(script)
        self.proc.stdin.flush()
        lines, end = [], time.time() + timeout
        while True:
            line = self.proc.stdout.readline()
            if not line:
                raise XsdbError("xsdb exited:\n" + "".join(lines))
            if self.verbose:
                print("xsdb:", line.rstrip())
            if _MARK in line and "puts" not in line:
                break
            lines.append(line)
            if time.time() > end:
                raise XsdbError("xsdb timeout")
        text = "".join(lines)
        for line in reversed(lines):
            if "@@ERR@@" in line and "puts" not in line:
                raise XsdbError(text.split("@@ERR@@", 1)[1].strip())
            if "@@OK@@" in line and "puts" not in line:
                return line.split("@@OK@@", 1)[1].strip()
        return text

    def close(self):
        if self.proc.poll() is None:
            self.proc.stdin.write("disconnect\nexit\n")
            self.proc.stdin.flush()
            try:
                self.proc.wait(10)
            except subprocess.TimeoutExpired:
                self.proc.kill()


class Board:
    def __init__(self, verbose=False):
        self.x = Xsdb(verbose=verbose)
        self.x.run("connect")

    def load(self, xsa=None, elf=None):
        """System reset, bitstream, PS init and runner (sw/scripts/run_jtag.tcl)."""
        script = SW_DIR / "scripts/run_jtag.tcl"
        self.x.run(f"set ::tpu_no_autorun 1; source {{{script}}}")
        self.x.run(f"tpu_load {{{xsa or ''}}} {{{elf or ''}}}", timeout=300)

    def _mem_target(self):
        self.x.run('targets -set -nocase -filter {name =~ "APU*"}')

    # ---- memory ----
    def write(self, addr, data: bytes):
        self._mem_target()
        f = self.x.tmp / "w.bin"
        f.write_bytes(data)
        self.x.run(f"dow -data {{{f}}} 0x{addr:x}", timeout=3600)

    def read(self, addr, length) -> bytes:
        self._mem_target()
        f = self.x.tmp / "r.bin"
        if f.exists():
            f.unlink()
        self.x.run(f"mrd -bin -file {{{f}}} 0x{addr:x} {(length + 3) // 4}", timeout=3600)
        return f.read_bytes()[:length]

    def read32(self, addr, count=1):
        return list(struct.unpack(f"<{count}I", self.read(addr, 4 * count)))

    def write32(self, addr, *values):
        self.write(addr, struct.pack(f"<{len(values)}I", *values))

    # ---- runner ----
    def log(self):
        """Text the runner printed on the UART (kept in DDR at LOG_ADDR)."""
        n = self.read32(LOG_ADDR)[0]
        if n == 0 or n > LOG_SIZE:
            return ""
        return self.read(LOG_ADDR + 4, n).decode("ascii", "replace")

    def mailbox(self):
        names = ["magic", "version", "selftest", "heartbeat", "seq", "ack", "njobs", "jobs_addr",
                 "done", "failed", "cycles_lo", "cycles_hi", "ticks_lo", "ticks_hi",
                 "timer_freq", "rsvd"]
        return dict(zip(names, self.read32(MAILBOX_ADDR, 16)))

    def wait_ready(self, timeout=30):
        end = time.time() + timeout
        while time.time() < end:
            mb = self.mailbox()
            if mb["magic"] == MAILBOX_MAGIC:
                return mb
            time.sleep(0.5)
        raise TimeoutError("runner not ready (no mailbox magic); see /dev/ttyUSB1")

    def run_jobs(self, jobs, timeout=600):
        """jobs: list of sw.host.tpu_stream.PackedJob. Returns (outputs, descriptors, mailbox)."""
        if len(jobs) > MAX_JOBS:
            raise ValueError(f"at most {MAX_JOBS} jobs per batch")
        align = lambda v: (v + 63) & ~63
        addr, blob, descs = DATA_ADDR, bytearray(), []
        for j in jobs:                                  # input streams
            in_addr = addr
            blob += j.stream + bytes(align(len(j.stream)) - len(j.stream))
            addr += align(len(j.stream))
            descs.append([j.dim_k, j.dim_mt, j.dim_nt, j.batch, in_addr, len(j.stream), 0, 0,
                          0, j.out_len, 0, 0, 0, 0, 0, 0])
        for d, j in zip(descs, jobs):                   # result buffers
            d[8] = addr
            addr += align(j.out_len)
        if addr > DATA_END:
            raise ValueError("batch does not fit the DDR data window")

        t0 = time.time()
        self.write(DATA_ADDR, bytes(blob))
        self.write(JOBS_ADDR, b"".join(struct.pack(JOB_FMT, *d) for d in descs))
        t_up = time.time() - t0

        mb = self.wait_ready()
        seq = (mb["seq"] + 1) & 0xFFFFFFFF
        self.write32(MAILBOX_ADDR + 0x18, len(jobs), JOBS_ADDR)
        self.write32(MAILBOX_ADDR + 0x10, seq)
        end = time.time() + timeout
        while self.read32(MAILBOX_ADDR + 0x14)[0] != seq:
            if time.time() > end:
                raise TimeoutError("runner did not finish the batch")
            time.sleep(0.2)
        mb = self.mailbox()

        t1 = time.time()
        results = [struct.unpack(JOB_FMT, self.read(JOBS_ADDR + 64 * i, 64))
                   for i in range(len(jobs))]
        out_start = descs[0][8]
        out_blob = self.read(out_start, addr - out_start)
        outputs = [out_blob[d[8] - out_start:d[8] - out_start + d[9]] for d in descs]
        t_down = time.time() - t1
        mb["upload_s"], mb["download_s"] = t_up, t_down
        mb["upload_bytes"], mb["download_bytes"] = len(blob), len(out_blob)
        return outputs, results, mb

    def close(self):
        self.x.close()
