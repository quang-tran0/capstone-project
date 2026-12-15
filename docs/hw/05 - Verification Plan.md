---
tags: [hw, spec, verification]
---

# Verification

← [Hardware spec index](00%20-%20Hardware%20Index.md)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

This document describes how the accelerator is verified. Every block is verified in simulation before it is integrated, and every integrated level is checked bit for bit against the NumPy golden model. Simulation does not replace the test on the board: the final check is the comparison of the embeddings computed on the KV260 with the outputs of NumPy and PyTorch.

## Strategy

Verification is organized in four levels, from single blocks to whole sentences on the board. Each level relies on the one below it, so that an error is found at the smallest level at which it can appear.

- **Block level.** Self-checking SystemVerilog tests in `hw/testcases/<block>/`, each with a reference model written in SystemVerilog, run on one common testbench `hw/tb/testbench.sv` that instantiates the blocks and selects the test with `+TESTNAME`. Directed tests cover every requirement ID; they are followed by long random runs with random stalls, resets and clears, at several block sizes.
- **Reference level.** `gemm_job` in `model/golden` computes Eq. (job) from exactly the job fields and reproduces every `Linear`, score and context output of the golden model bit for bit on real tensors (T09, `model/golden/check_gemm_job.py`).
- **Datapath level.** `gemm_tile` and above read input and expected-output vectors exported from the NumPy model (`hw/testcases/<block>/vectors/`) and compare every output word (figure "Golden-vector testbench for `gemm_tile` and above").
- **System level.** Software on the PS runs whole sentences through the accelerator and compares the final embeddings with the NumPy model (bit-exact, Q5) and with PyTorch (cosine $\ge 0.998$, Q6; minimum and mean reported). Q6 is measured on public multilingual benchmarks (golden model on the PC, which the board reproduces bit for bit) and on the sentences run on the board (decision 0012); there is no separate fixed set of 100 sentences.

> Figure omitted (Golden-vector testbench for `gemm_tile` and above); the TikZ source is in git history (`docs/draft/figures/`).

## Simulators

The tests run on QuestaSim through the Makefile in `hw/sim/`, or on Vivado xsim with `hw/sim/xsim_regress.sh`, which runs the whole regression list the same way (needed where the local QuestaSim cannot compile the RTL, such as 10.2c); Vivado xsim is also used to inspect waveforms. Table "Simulation flows (`hw/sim/Makefile`)" lists the available flows.

**Table: Simulation flows (`hw/sim/Makefile`)**

| Command | Simulator | Runs |
| --- | --- | --- |
| `make regress` | QuestaSim | Every entry of `hw/sim/regress.list` (test, number of random seeds, block sizes); report in `hw/sim/regress.rpt` |
| `make all TESTNAME=<test>` | QuestaSim | One test; `SEED`, `RUNARG` (e.g. `-gSA_ROWS=3`), `WAVE=1` |
| `xsim_wave.sh <test>` | Vivado xsim | One test with its waveform |
| `bash hw/sim/xsim_regress.sh "$(pwd)" <report>` | Vivado xsim | Every entry of `hw/sim/regress.list`, same pass rule as `make run` (from the repo root, Git Bash or Linux) |

## Test Plan

Table "Test plan" lists every test with the block it targets, the requirements it covers and its current status. All tests in simulation pass (last complete run: `results/2026-12-15-regression-xsim/`). Code coverage of the RTL as configured in the TPU top (`COV=1 bash hw/sim/xsim_regress.sh`, `results/2026-12-15-coverage-xsim/`): statements 99.5 %, branches 99.1 %, conditions 97.5 %; every uncovered item is explained there; the board test T17 passes its bit-exact part and partly its cosine part (long sentences). {

| ID | Block | Test | Description | Status |
| --- | --- | --- | --- | --- |
| **ID** | **Block** | **Test** | **Description** | **Status** |
| T01 | `pe` | reset | R1, R7: reset during accumulate and clear. | passed |
| T02 | `pe` | mac | R2, R8: directed MACs, extreme pairs $-128$, $127$. | passed |
| T03 | `pe` | stall | R3–R5: hold on `step_en` = 0 and on invalid operands. | passed |
| T04 | `pe` | clear | R6: clear during stall, clear with a valid MAC. | passed |
| T05 | `pe` | overflow | R9: wrap past $2^{31}$. | passed |
| T06 | `systolic_array` | matmul | Random $A$, $B$, valid bubbles and stalls, compared with a matrix product. | done |
| T07 | `systolic_array` | clear | New tile with `acc_clear` only. | done |
| T08 | `sync_fifo` | fifo | FI1–FI7: reset with pending requests, read on empty (no bypass), write when full, read and write while full, pointer wrap, random with periodic reset. | done |
| T09 | ref. model | gemm_job | NumPy `gemm_job` reproduces `Linear`, score and context outputs bit for bit (3,844,368 results, 0 mismatches). | done |
| T10 | `skew_buffer` | skew | SK1–SK5: reset, lane $i$ delayed by exactly $i$ steps, stalls, per-lane valids, random; 1, 2, 5 and 16 lanes. | done |
| T11 | `array_drain` | drain | DR1–DR7: reset, row order and timing, back-pressure, sampling and back-to-back tiles, start while busy, random; $1\times1$ to $16\times16$. | done |
| T12 | `rescale_unit` | rescale | RS1–RS7: every shift in $[-16,61]$, rounding ties, field corners, overflow, throughput, back-pressure, random; 3,880 real elements of all job types from NumPy (`check_gemm_job.py –export`). | done |
| T13 | `a_buffer`, `b_tile_buffer` | ram | BF1–BF9: reset, full-depth fill and read-back, latency 3, back-pressure, random reads and writes; ping-pong with $K$ up to 1536, flags, ignored commit / release / writes, random. | done |
| T14 | `gemm_tile` | tile | GT1–GT8: reset, identity tile, tile period, random tiles with stalls, back-pressure, $K = 1536$; 16 real MiniLM tiles of all job types from NumPy (`check_gemm_job.py –export-tiles`), bit-exact. | done |
| T15 | `gemm_loader`, `out_packer` | stream | Loader LD1–LD8 (beat destinations, Row Table, sub-jobs, bank back-pressure, `tlast` errors, random); packer OP1–OP7 (beat order, `tlast`, `done`, overflow, reset, one beat per cycle, back-pressure, random jobs up to 9,216 tiles). | done |
| T16 | `tpu_top` | job | Through AXI4-Lite and AXI4-Stream as the PS runs it: random jobs of every shape, weight job as two transfers, $\mathtt{BATCH} = 12$, overflow, `PROTO_ERR`, soft reset; 16 real MiniLM tiles of all job types as jobs, bit-exact vs. NumPy. | done |
| T17 | board | sentence | 100 reference sentences: bit-exact vs. NumPy, cosine $\ge 0.998$ vs. PyTorch. | – |
| T18 | `gemm_ctrl` | ctrl | GC1–GC8 in a harness of the real loader, buffers, tile and packer: random jobs vs. Eq. (job), `BATCH` up to 12, back-pressure, reset, $K = 1536$, tile period $K + 49$; 8 of 11 injected bugs caught, 3 equivalent. | done |
| T19 | `axil_regs` | regs | AX1–AX8: reset values, fields, reserved bits, `wstrb`, writes while busy, START / SOFT_RESET pulses, irq, W1C flags, `CYCLES`, channel order and delays, random accesses vs. a model; 10 of 10 injected bugs caught. | done |

## Sign-off Criteria

A block is considered complete when all of the following conditions hold:

1. all its tests in table "Test plan" pass with no mismatch;
2. injected bugs (wrong sign extension, missing stall, swapped priority of reset and clear, …) are caught by the testbench;
3. post-place-and-route timing on `xck26-sfvc784-2LV-c` at the target clock has no setup, hold or pulse-width violation, and utilization is reported (the post-route reports in `hw/synth/reports/`);
4. its spec file in `docs/hw/` and its status in the module table of the [Hardware spec index](00%20-%20Hardware%20Index.md) are up to date.
