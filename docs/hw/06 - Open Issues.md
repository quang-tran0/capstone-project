---
tags: [hw, spec, open-issues]
---

# Open Issues

← [Hardware spec index](00%20-%20Hardware%20Index.md)

> Ported from the former design specification (`docs/draft/`, removed; last version in commit `95bce58`). Figures and waveforms were not ported; their TikZ sources are in that commit.

Decisions still to be taken and known gaps between these specs, the RTL and the NumPy model. When an item is resolved, update the affected spec file and move the row to table "Resolved issues". The "Rev." column gives the revision of the former LaTeX specification in which an issue was resolved.

**Table: Open issues**

| ID | Issue | Plan / affected |
| --- | --- | --- |
| I04 | DMA duty (50 %), PS cost per element and driver overhead per job are assumptions. | Measured on the board; the 100 ms PL target holds down to 25 % duty. |
| I05 | Pipeline depth of `rescale_unit`; `VERSION` format. | Decided with the RTL. |
| I06 | Drain and skew flush cost 49 of $K+49$ cycles per tile (87.6 % utilization). | Stretch: pass a "first" bit with the operands instead of a global `acc_clear` and drain from a shadow register, so tiles overlap. |

**Table: Resolved issues**

| Rev. | Issue | Resolution |
| --- | --- | --- |
| 2026-12 | I07: block descriptions existed both in the LaTeX specification and in `docs/hw/`. | The LaTeX specification was removed; `docs/hw/` is the reference. |
| 0.13 | I09: the GEMM Tile met 200 MHz with only 0.343 ns slack on the row-field path. | The whole `tpu_top` meets 200 MHz with 0.610 ns (run of 2026-12-13; its critical path now ends at the same rescale DSP inputs, from the row fields) (post-route reports in `hw/synth/reports/`); no change needed. |
| 0.9 | I10: the column fields of a tile must stay valid while the next COL packet arrives. | The 6 COL header beats are stored in words 1536 to 1541 of the B Tile Buffer bank, double-buffered with the tile ([GEMM Loader](gemm_loader.md)). |
| 0.8 | I03: URAM read latency at 200 MHz. | Read pipeline of 3 cycles (URAM read, output register, cascade register) in both buffers; timing met (post-route reports in `hw/synth/reports/`). |
| 0.7 | I02: `step_en` fans out to 256 PEs and may fail timing in the full design. | `gemm_tile` drives `step_en` and `acc_clear` from registers replicated with `max_fanout = 32`; they are not on the critical path of the tile (post-route reports in `hw/synth/reports/`). |
| 0.5 | I01: the fused row/column scale fields were not proven bit-exact. | `gemm_job` reproduces all products of the golden model bit for bit (T09, table "Job field values on real data (4 inputs, 12 layers)"). |
| 0.4 | `sync_fifo` reads asynchronously and cannot map to the 2 BRAM36 planned for a $512\times128$ Output FIFO. | Output FIFO reduced to $64\times128$ (one tile of output) in LUTRAM with the existing `sync_fifo`; a deeper FIFO does not raise throughput ([Synchronous FIFO](sync_fifo.md)). |
| 0.3 | Whether the skew buffer registers the array inputs. | Lane 0 is a wire, lanes 1–15 end in a flip-flop; row and column 0 are fed from the URAM output register ([Skew Buffer](skew_buffer.md)). |
| 0.2 | Custom DMA engine with address registers. | Xilinx `axi_dma` + AXI4-Stream (PYNQ driver). |
| 0.2 | Weights do not fit on chip; layout of $B$ in DDR. | Weight blob of ready-to-stream COL packets. |
| 0.2 | Tile order and buffer sizes. | Column tile outer; whole $A$ in 6 URAM, ping-pong $B$ in 2 URAM. |
| 0.2 | Runtime quantization needs a $\approx$55-bit multiply. | Quantization runs on the PS in the MVP. |
| 0.2 | Per-channel barrel shifter in the rescale path. | Accepted: one 54-bit shifter per column, $\approx$300 LUT. |
| 0.2 | One DSP per INT8 MAC. | Accepted: 304 DSP (24.4 %); the PL does not bound latency. |
