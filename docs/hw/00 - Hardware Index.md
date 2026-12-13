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
| `pe` | [pe](pe.md) | ✅ | 🔄 being rewritten | ⬜ | INT8 MAC, forwards A/B |
| `systolic_array` | [systolic_array](systolic_array.md) | ✅ | ✅ | ✅ 16×16 @ 200 MHz, OOC | Output-stationary mesh; see synthesis results below |
| `sync_fifo` | [sync_fifo](sync_fifo.md) | ✅ | ✅ | ⬜ | Single-clock FIFO, show-ahead read |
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
| `tpu_top` | [interface](01%20-%20Interface.md) | ✅ | ✅ | ✅ whole PL core @ 200 MHz, OOC | All blocks wired, AXI4-Lite + AXIS, soft reset, GEMM / operator job switch; real MiniLM tiles bit-exact |
| `op_row_buffer` | [op_engine](op_engine.md#row-buffer-op_row_buffer) | ✅ | ✅ (via `op_engine`) | ✅ @ 200 MHz, OOC | Ping-pong row store, sum / max / min of each row |
| `recip_unit` | [op_engine](op_engine.md#softmax-unit-softmax_unit-recip_unit) | ✅ | ✅ (via `op_engine`) | ✅ @ 200 MHz, OOC | 1/x as m·2^-n, bit-exact with `reciprocal_fixed` |
| `rsqrt_unit` | [op_engine](op_engine.md#layernorm-unit-layernorm_unit-rsqrt_unit) | ✅ | ✅ (via `op_engine`) | ✅ @ 200 MHz, OOC | 1/sqrt(x) as m·2^-n, bit-exact with `rsqrt_fixed` |
| `quant_unit` | [op_engine](op_engine.md#quantize-unit-quant_unit) | ✅ | ✅ (via `op_engine`) | ✅ @ 200 MHz, OOC | Per-row INT8 codes + scale, bit-exact with `quantize` |
| `softmax_unit` | [op_engine](op_engine.md#softmax-unit-softmax_unit-recip_unit) | ✅ | ✅ (via `op_engine`) | ✅ @ 200 MHz, OOC | Codes, E and 1/(127E), bit-exact with `softmax_fixed` |
| `layernorm_unit` | [op_engine](op_engine.md#layernorm-unit-layernorm_unit-rsqrt_unit) | ✅ | ✅ (via `op_engine`) | ✅ @ 200 MHz, OOC | Bit-exact with `IntLayerNorm.normalize` |
| `gelu_unit` | [op_engine](op_engine.md#gelu-unit-gelu_unit) | ✅ | ✅ (via `op_engine`) | ✅ @ 200 MHz, OOC | 4 lanes, bit-exact with `gelu_fixed` |
| `op_engine` | [op_engine](op_engine.md) | ✅ | ✅ T20, T21 | ✅ @ 200 MHz, OOC | Operator jobs: QUANT, LAYERNORM, SOFTMAX, GELU (stretch goal) |

✅ done · 🔄 in progress · ⬜ not started

Update this table in the same commit whenever a module's status changes.

## Synthesis results

Run out of context (OOC) with Vivado 2025.1 on `xck26-sfvc784-2LV-c`:

```bash
vivado -mode batch -source hw/synth/run_ooc.tcl -tclargs <block> [clock_mhz]
```

Reports land in `hw/synth/reports/<block>/` (`timing_target.rpt`, `utilization.rpt`,
`utilization_hier.rpt`); checkpoints and logs in `hw/synth/build/` (not tracked).

### `systolic_array` 16 × 16, 200 MHz (5.000 ns)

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

### Operator Engine and `tpu_top` with the engine, 200 MHz (5.000 ns)

Each block is wrapped by `<block>_ooc` (`hw/synth/wrappers/`), which registers every input and
output. Resources are those of the block instance (`utilization_hier.rpt`, without the wrapper
registers); BRAM tiles from `utilization.rpt`. Every run: 0 failing setup, hold and pulse-width
endpoints (TNS = THS = TPWS = 0).

| Block | WNS (ns) | WHS (ns) | WPWS (ns) | LUT | FF | DSP | BRAM tiles | URAM |
|---|---|---|---|---|---|---|---|---|
| `op_row_buffer` (1536) | 1.186 | 0.011 | 1.738 | 539 | 456 | 0 | 4 | 0 |
| `recip_unit` | 1.877 | 0.011 | 1.738 | 147 | 45 | 2 | 0.5 | 0 |
| `rsqrt_unit` | 2.141 | 0.024 | 1.738 | 125 | 132 | 3 | 0.5 | 0 |
| `gelu_unit` | 2.089 | 0.011 | 1.738 | 609 | 432 | 8 | 0 | 0 |
| `quant_unit` | 0.797 | 0.011 | 1.738 | 2 148 | 1 339 | 10 | 4.5 | 0 |
| `softmax_unit` | 1.416 | 0.010 | 1.738 | 1 238 | 931 | 6 | 5.5 | 0 |
| `layernorm_unit` | 0.785 | 0.011 | 1.738 | 2 411 | 1 722 | 27 | 4.5 | 0 |
| `op_engine` | 0.519 | 0.010 | 1.738 | 6 383 | 4 507 | 51 | 15.5 | 0 |
| `axil_regs` (with OP registers) | 2.876 | 0.025 | 2.225 | 105 | 153 | 0 | 0 | 0 |
| **`tpu_top`** (with the engine) | **0.459** | **0.002** | **1.700** | **20 569** | **18 217** | **355** | **15.5** | **8** |

`tpu_top` uses 17.56 % of the LUTs (117 120), 7.78 % of the FFs (234 240), 28.45 % of the DSP
slices (1 248), 10.76 % of the BRAM tiles (144) and 12.50 % of the URAM (64). Inside it the
engine (`u_ops`) takes 6 519 LUTs, 4 498 FFs, 51 DSP and 12 RAMB36 + 5 RAMB18; the GEMM blocks are
unchanged (`u_tile` 12 776 LUTs, 304 DSP). Critical path of `tpu_top`: in `u_ops/u_layernorm`, the
bank select of the row buffer → `len * max` product (`lmax`, DSP), 0.459 ns; of `op_engine` alone:
the Φ ROM of `gelu_unit` → its DSP product, 0.519 ns. Before the engine, `tpu_top` had WNS
0.490 ns with 14 011 LUTs and 304 DSP (commit `7b41bfb`).

The complete block design with this core (PS, `axi_dma`, SmartConnects, MMCM), built by
`hw/bd/build_system.tcl` with the tag `ops` (reports in `hw/synth/reports/system_ops/`), meets
200 MHz with WNS 0.268 ns, WHS 0.010 ns, WPWS 1.000 ns (0 failing endpoints) and uses 25 576 LUTs
(21.84 %), 26 354 FFs (11.25 %), 355 DSP (28.45 %), 20.5 BRAM tiles (14.24 %), 8 URAM (12.50 %)
and 1 MMCM. The board measurements of phase 1 use the build without the engine
(`hw/synth/reports/system/`).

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
