// Official RTL of the MiniLM accelerator, in compile order (packages first).
// Paths are relative to this directory (hw/rtl/); tools prefix them with it:
//   hw/sim/Makefile, hw/sim/xsim_wave.sh, hw/synth/run_ooc.tcl.
// Reference-only RTL (see CLAUDE.md, Rules) must never be listed here.

// ---- packages ----
pkg/tpu_pkg.sv
ops/ops_lut_pkg.sv

// ---- common ----
common/sync_fifo.sv

// ---- gemm_tile ----
gemm/pe.sv
gemm/systolic_array.sv
gemm/skew_buffer.sv
gemm/array_drain.sv
gemm/rescale_unit.sv
gemm/gemm_tile.sv

// ---- memories ----
mem/a_buffer.sv
mem/b_tile_buffer.sv

// ---- AXI side ----
axi/gemm_loader.sv
axi/out_packer.sv
axi/axil_regs.sv

// ---- control ----
ctrl/gemm_ctrl.sv

// ---- operators (stretch: nonlinear operators in the PL) ----
ops/op_row_buffer.sv
ops/recip_unit.sv
ops/rsqrt_unit.sv
ops/gelu_unit.sv
ops/quant_unit.sv
ops/softmax_unit.sv
ops/layernorm_unit.sv
ops/op_engine.sv

// ---- top ----
top/tpu_top.sv
