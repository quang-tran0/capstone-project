---
tags: [hw, spec, index]
---

# Hardware specs (PL)

Every official RTL module has a spec file here: function, ports, behavior, timing, bit widths,
verification and synthesis results. Algorithms and arithmetic are explained in the
[guide](../guide/00%20-%20Index.md); a spec only describes **what a module does and how to use it**.

Target: KV260, part `xck26-sfvc784-2LV-c`.

## System documents

| Document | Content |
| --- | --- |
| [01 - Interface](01%20-%20Interface.md) | `tpu_top` parameters and ports, block design, top-level wiring, soft reset |
| [02 - Architecture](02%20-%20Architecture.md) | Overview, clocking and reset, number formats, the GEMM job, **stream format**, dataflow, tiling, performance budget |
| [03 - Register Map](03%20-%20Register%20Map.md) | AXI4-Lite registers and fields |
| [04 - Programming Model](04%20-%20Programming%20Model.md) | What the PS does: offline preparation, initialization, one job, one sentence |
| [05 - Verification Plan](05%20-%20Verification%20Plan.md) | Strategy, simulators, test plan T01–T19, sign-off criteria |
| [06 - Open Issues](06%20-%20Open%20Issues.md) | Open and resolved design issues |

These files and the block specs below were ported from the former LaTeX design specification
(`docs/draft/`, removed; last version in commit `95bce58`). Its figures and waveforms were not
ported; their TikZ sources are in that commit. New system-level or block specs are written in
Markdown here.

## Block diagram

```mermaid
flowchart TD
    MEM["Memory / AXI<br/>(A, B, scale, bias)"] --> SKA["skew_buffer (A)"]
    MEM --> SKB["skew_buffer (B)"]
    SKA --> SA["systolic_array<br/>16 × 16 PE"]
    SKB --> SA
    SA --> DR["array_drain<br/>1 row / cycle"]
    DR --> RS["rescale_unit × 16<br/>× m, shift n, + bias"]
    MEM -. scale, bias .-> RS
    RS --> OUT["Q.16 → memory / AXI"]

    subgraph GT [gemm_tile]
        SKA
        SKB
        SA
        DR
        RS
    end
```

## Modules

| Module | Spec | RTL | Testbench | Synth | Notes |
| --- | --- | --- | --- | --- | --- |
| `pe` | [pe](pe.md) | ✅ | ✅ | ⬜ | INT8 MAC, forwards A/B; synthesized inside `systolic_array` only |
| `systolic_array` | [systolic_array](systolic_array.md) | ✅ | ✅ | ✅ 16×16 @ 200 MHz, OOC | Output-stationary mesh; see synthesis results below |
| `sync_fifo` | [sync_fifo](sync_fifo.md) | ✅ | ✅ | ✅ 64×128 LUTRAM @ 200 MHz, OOC | Single-clock FIFO, show-ahead read |
| `skew_buffer` | [skew_buffer](skew_buffer.md) | ✅ | ✅ | ✅ 16 lanes @ 200 MHz, OOC | Lane i delayed by i steps; lane 0 is a wire |
| `array_drain` | [array_drain](array_drain.md) | ✅ | ✅ | ✅ 16×16×32 @ 200 MHz, OOC | Reads results one row per cycle, valid/ready |
| `rescale_unit` | [rescale_unit](rescale_unit.md) | ✅ | ✅ | ✅ 1 unit @ 200 MHz, OOC | Bit-exact with `gemm_job` / `Scale.rescale`; 7-stage pipeline |
| `gemm_tile` | [gemm_tile](gemm_tile.md) | ✅ | ✅ | ✅ whole tile @ 200 MHz, OOC | Sequencer + skew, array, drain, 16 rescale; bit-exact on real MiniLM tiles |
| `a_buffer` | [buffers](buffers.md) | ✅ | ✅ | ✅ 6 URAM @ 200 MHz, OOC | Whole A of a job, read latency 3 |
| `b_tile_buffer` | [buffers](buffers.md) | ✅ | ✅ | ✅ 2 URAM @ 200 MHz, OOC | Ping-pong B tiles, read latency 3 |
| `gemm_loader` | [gemm_loader](gemm_loader.md) | ✅ | ✅ | ✅ @ 200 MHz, OOC | AXIS in → A Buffer, Row Table, B Tile Buffer; tlast checks |
| `out_packer` | [out_packer](out_packer.md) | ✅ | ✅ | ✅ @ 200 MHz, OOC | Rows → Output FIFO (16 rows) → 4 beats → AXIS out; tlast, done |
| `gemm_ctrl` | [gemm_ctrl](gemm_ctrl.md) | ✅ | ✅ | ✅ @ 200 MHz, OOC | Tile loops, buffer reads, tile commands, B / A release |
| `axil_regs` | [axil_regs](axil_regs.md) | ✅ | ✅ | ✅ @ 200 MHz, OOC | Register map, START / SOFT_RESET pulses, STATUS, CYCLES, irq |
| `tpu_top` | [interface](01%20-%20Interface.md) | ✅ | ✅ | ✅ whole PL core @ 200 MHz, OOC | All blocks wired, AXI4-Lite + AXIS, soft reset; real MiniLM tiles bit-exact |

✅ done · 🔄 in progress · ⬜ not started

Update this table in the same commit whenever a module's status changes.

## Synthesis results

Run out of context (OOC) with Vivado 2025.1 on `xck26-sfvc784-2LV-c`:

```bash
vivado -mode batch -source hw/synth/run_ooc.tcl -tclargs <block> [clock_mhz]
```

Reports land in `hw/synth/reports/<block>/` (`timing_target.rpt`, `utilization.rpt`,
`utilization_hier.rpt`, and `run_info.txt` with the OS, CPU, threads, Vivado version and commit
of the run); checkpoints and logs in `hw/synth/build/` (not tracked).

Post-route slack and LUT counts differ slightly between machines for the same netlist
([decision 0007](../decisions/0007-record-synth-run-machine.md)): compare numbers only between
runs on the same machine and OS, or say that they differ.

The 12 blocks of the table other than `pe` and `systolic_array` were last run on 2026-12-13 (Vivado
2025.1 win64, Windows 11, i7-10750H), after `begin`/`end` were added to their RTL; the post-synthesis netlists are
structurally identical to those of the previous RTL, and every block meets 200 MHz with no failing
setup, hold or pulse-width endpoint. The block specs quote these runs.

### `systolic_array` 16 × 16, 200 MHz (5.000 ns)

Run on 2026-11-06 under Arch Linux (Vivado 2025.1 lin64), on Quang's laptop.

Top `systolic_array_ooc` (`hw/synth/wrappers/`) registers every array input, as `skew_buffer` and
the controller will; `acc_out` comes straight from the PE registers.

| Check | Result |
|---|---|
| Setup | WNS 1.070 ns, TNS 0.000 ns (0 / 32 576 failing) |
| Hold | WHS 0.010 ns, THS 0.000 ns (0 / 32 576 failing) |
| Pulse width | WPWS 2.225 ns, TPWS 0.000 ns |
| Critical path | `step_en` register → DSP `CEA2` of `row[10].col[1]`, 93.8 % routing (fanout to 256 PEs) |

| Resource | `systolic_array` | Whole OOC top | Available | Top use |
|---|---|---|---|---|
| LUT | 143 | 143 | 117 120 | 0.12 % |
| FF | 3 808 | 4 099 (+291 wrapper) | 234 240 | 1.75 % |
| DSP48E2 | 256 | 256 | 1 248 | 20.51 % |
| BRAM tile / URAM | 0 / 0 | 0 / 0 | 144 / 64 | 0 % |

Methodology: only TIMING-18 (no input/output delay on the OOC ports), expected out of context.
This is a timing check for the target FPGA, not a test on the board.

## Spec template

New spec files follow this outline (see [pe](pe.md) as an example). The block specs ported
from the LaTeX specification use a shorter one: Position in the Design, Interface, Operation,
Functional Requirements (the requirement IDs checked by the tests), Implementation Results.

1. **Function**: one or two sentences, position in the system.
2. **Parameters**: name, default, meaning.
3. **Ports**: name, direction, width, signedness, meaning.
4. **Behavior**: requirement tables R1, R2… in priority order; the testbench checks exactly these IDs.
5. **Timing**: latency, throughput, stall behavior, waveform if needed.
6. **Bit widths**: why they are sufficient; the matching NumPy function if bit-exactness is required.
7. **Verification**: which behavior is tested where.
8. **Synthesis results**: clock, WNS/TNS, WHS/THS, pulse width, LUT/FF/DSP/BRAM, report path.
9. **Change history**: major changes and their reasons.

## Conventions

- **Synchronous**, active-low reset (`rst_n`).
- All registers capture on the rising edge of `clk`; there is currently a single clock domain.
- `step_en` is the array-wide stall signal; `valid` travels with the data through every stage.
- Signed data is declared `signed` explicitly; signed right shifts use `>>>`.
- Every RTL change must come with post-place-and-route timing and utilization results (see the root `CLAUDE.md`).
