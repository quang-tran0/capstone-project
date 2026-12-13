---
tags: [hw, spec, interface]
---

# Interface

← [Hardware spec index](00%20-%20Hardware%20Index.md)

RTL: [`hw/rtl/top/tpu_top.sv`](../../hw/rtl/top/tpu_top.sv) · Tests: [`hw/testcases/tpu_top/`](../../hw/testcases/tpu_top/)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

This document describes the TPU top, `tpu_top` (`hw/rtl/top/tpu_top.sv`), as it is seen from the rest of the system. The TPU top is the single module that the Vivado block design instantiates for the accelerator; everything that the PS and the DMA know about the accelerator passes through its ports. The chapter first lists the parameters fixed at build time and the ports of the module (figure "`tpu_top` ports"), then shows how the module is integrated in the KV260 block design, and finally how it wires its internal blocks together. The interfaces of the internal blocks themselves are given with each block in [Functional Description](00%20-%20Hardware%20Index.md).

> Figure omitted (`tpu_top` ports); the TikZ source is in git history (`docs/draft/figures/`).

## Parameters

Table "Design parameters" lists the design parameters. They are fixed when the bitstream is built, and the software cannot change them.

**Table: Design parameters**

| Parameter | Default | Range | Description |
| --- | --- | --- | --- |
| `ROWS` | 16 | fixed | Rows of the PE array = rows of $A$ per tile. |
| `COLS` | 16 | fixed | Columns of the PE array = columns of $B$ per tile. |
| `A_WIDTH` | 8 | fixed | Width of operand $A$ codes, signed. |
| `B_WIDTH` | 8 | fixed | Width of operand $B$ codes, signed. |
| `ACC_WIDTH` | 32 | $\ge 26$ | Width of the PE accumulator, signed. |
| `K_MAX` | 1536 | fixed | Largest inner dimension; sizes `a_buffer` and `b_tile_buffer`. |
| `MT_MAX` | 8 | fixed | Largest number of row tiles ($M \le 128$). |

The array size $\mathtt{ROWS} = \mathtt{COLS} = 16$ is a system-level decision rather than a limit of the RTL: with this size, one 128-bit stream beat carries exactly one edge vector of the array, that is, 16 INT8 codes. The underlying `pe` and `systolic_array` remain parameterized and are tested at other sizes. The accumulator width `ACC_WIDTH` = 32 is sufficient for every product of the model. With $K\le1536$ and codes in $[-127,127]$, the accumulator is bounded by $|\mathrm{acc}|\le1536\cdot127^2 = 24,774,144 < 2^{25}$, which requires 26 signed bits.

## Signal Description

Table "Port list" lists the ports of the TPU top, grouped by interface. All inputs are sampled and all outputs are driven on the rising edge of `clk`. Only the AXI signals that the design actually uses are listed.

**Table: Port list**

| Signal | Direction | Width | Description |
| --- | --- | --- | --- |
| **Clock and reset** | | | |
| `clk` | in | 1 | `pl_clk0`, 200 MHz; also clocks the DMA and interconnect. |
| `rst_n` | in | 1 | `peripheral_aresetn` of `proc_sys_reset`; synchronous, active low. |
| **AXI4-Lite slave, job registers** | | | |
| `s_axil_aw*`, `s_axil_w*`, `s_axil_b*` | – | – | Write address, data, response. |
| `s_axil_ar*`, `s_axil_r*` | – | – | Read address, data. |
| `s_axil_awaddr`, `s_axil_araddr` | in | 6 | Byte address; bits [1:0] ignored. |
| `s_axil_wdata`, `s_axil_rdata` | in / out | 32 | Write / read data. |
| **AXI4-Stream slave, operands** | | | |
| `s_axis_tdata` | in | 128 | ROW and COL packets ([Stream Format](02%20-%20Architecture.md#stream-format)), or the rows of an operator job ([Operator Engine](op_engine.md#stream-format)); byte 0 = lane 0. |
| `s_axis_tvalid`, `s_axis_tready` | in / out | 1 | Handshake. |
| `s_axis_tlast` | in | 1 | End of the MM2S transfer; checked against the job dimensions. |
| **AXI4-Stream master, results** | | | |
| `m_axis_tdata` | out | 128 | Four int32 Q.16 results per beat; for an operator job, its output rows ([Operator Engine](op_engine.md#stream-format)). |
| `m_axis_tvalid`, `m_axis_tready` | out / in | 1 | Handshake. |
| `m_axis_tlast` | out | 1 | Last beat of the job. |
| **Interrupt** | | | |
| `irq` | out | 1 | Job done, active high, level sensitive; to `pl_ps_irq0[2]`. |

## Block Design

The TPU top is integrated in a Vivado block design together with the Zynq UltraScale+ processing system, an AXI DMA and the SmartConnect interconnects. Table "Integration in the Vivado block design" summarizes how the control path, the data path and the interrupts are connected.

**Table: Integration in the Vivado block design**

| Item | Choice |
| --- | --- |
| Control | `M_AXI_HPM0_FPD` → SmartConnect → `tpu_top` AXI4-Lite at `0xA000_0000` (64 KiB) and `axi_dma` at `0xA001_0000` (64 KiB). |
| Data | `axi_dma` in simple mode (no scatter-gather, as required by the PYNQ driver; 128-bit stream, 26-bit length) → SmartConnect → `S_AXI_HP0_FPD`. |
| Interrupts | `pl_ps_irq0[0]` DMA MM2S, `[1]` DMA S2MM, `[2]` `tpu_top` job done. |

## Top-level Structure

The TPU top instantiates the blocks of figure "PL submodules of the TPU top" and wires them together as listed in table "`tpu_top` wiring". Apart from the datapath reset described below, it adds no logic of its own except the switch between the GEMM datapath and the Operator Engine, so its behavior is entirely defined by the blocks of [Functional Description](00%20-%20Hardware%20Index.md).

**Table: `tpu_top` wiring**

| From | To |
| --- | --- |
| `s_axil_*`, `irq` | `axil_regs` ([AXI4-Lite Registers](axil_regs.md)) |
| `start`, `dim_*` of `axil_regs` | `gemm_loader`, `gemm_ctrl`, `out_packer`, in the same cycle, when `OP` = 0 |
| `start`, `op`, `op_len`, `op_rows` of `axil_regs` | `op_engine` ([Operator Engine](op_engine.md)), when `OP` = 1..4; `START` with `OP` = 5..7 reaches neither datapath |
| `s_axis_*` | `OP` = 0: `gemm_loader`; `OP` ≠ 0: `op_engine`. `OP` cannot change during a job. For `OP` = 0 `gemm_loader`; its write ports to `a_buffer` and `b_tile_buffer`, `a_ready` / `a_release` and the Row Table to `gemm_ctrl` |
| Read ports of both buffers | Requests from `gemm_ctrl` (one `rd_req_valid`, one `rd_ready`, tag width 1); read data to `gemm_tile` `in_a` / `in_b` |
| `gemm_ctrl` `cmd_*`, `in_valid` | `gemm_tile` |
| `gemm_tile` `out_*` | `out_packer`; its stream is `m_axis_*` when `OP` = 0 |
| `op_engine` `m_t*` | `m_axis_*` when `OP` ≠ 0 |
| `gemm_ctrl` `busy`, `done`; `op_engine` `busy`, `done` | `axil_regs`: `STATUS.BUSY`, `STATUS.DONE` (OR of both) |
| `out_packer` `overflow`; `op_engine` `overflow` | `axil_regs`: `STATUS.OVERFLOW` (OR of both) |
| `gemm_loader` `proto_err`; `op_engine` `proto_err` | `axil_regs`: `STATUS.PROTO_ERR` (OR of both levels) |

**Reset.** The system reset `rst_n` resets the whole module. The soft reset `CTRL.SOFT_RESET`, in contrast, resets only the datapath: the loader, the read pipelines and bank state of the buffers, the controller, the tile, the packer and the Operator Engine. The registers, including the dimensions and `IRQ_EN`, keep their values, and `STATUS.BUSY` falls. This lets the software abort a job without reprogramming the accelerator. The datapath reset is formed as $\mathtt{rst\_n} \wedge \neg\mathtt{soft\_reset}$ and passes through one register, so it reaches the datapath one cycle after either source and drives its large fan-out from a flip-flop.

**Verification.** The tests in `hw/testcases/tpu_top/` drive the TPU top in the same way as the PS does ([Running One Job](04%20-%20Programming%20Model.md#running-one-job)): they write the job registers through AXI4-Lite, send the input stream, and read `STATUS` and `CYCLES` after `irq` (T16). The tests cover random jobs of every shape, including a weight job sent as two transfers, batched heads with $\mathtt{BATCH} = 12$ and overflowing fields. They also run the 16 real MiniLM tiles of [GEMM Tile](gemm_tile.md) as complete jobs, bit-exact against NumPy, as well as `tlast` errors (`PROTO_ERR` is set while the results remain complete) and a soft reset in the middle of a job. To check that the tests are sensitive to wiring errors, bugs were injected into the TPU top (the soft reset left unconnected, the overflow or `proto_err` signal left open, the lanes reversed); all of them are caught.

**Implementation.** Placed and routed on its own, the whole TPU top meets the 200 MHz target and uses 14,011 LUTs, 13,060 flip-flops, 304 DSP slices and 8 URAM blocks, with no block RAM (post-route reports in `hw/synth/reports/`).
