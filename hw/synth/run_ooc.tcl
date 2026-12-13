# Out-of-context synthesis + place-and-route for one RTL block on the KV260.
#
#   vivado -mode batch -source hw/synth/run_ooc.tcl -tclargs <block> [clock_mhz]
#
# <block>: systolic_array, skew_buffer, array_drain, sync_fifo, rescale_unit, gemm_tile, a_buffer, b_tile_buffer, gemm_loader, out_packer, gemm_ctrl, axil_regs, op_row_buffer,
#          recip_unit, rsqrt_unit, gelu_unit, quant_unit, softmax_unit, layernorm_unit, op_engine,
#          tpu_top (more blocks are added to the table below).
# Checkpoints/logs go to hw/synth/build/<block>/ (ignored by git); the reports
# required by CLAUDE.md go to hw/synth/reports/<block>/:
#   timing_target.rpt   report_timing_summary (setup, hold, pulse width)
#   utilization.rpt     report_utilization (flat and hierarchical)

set script_dir [file dirname [file normalize [info script]]]
set hw_dir     [file normalize "$script_dir/.."]
set part       xck26-sfvc784-2LV-c

set block [lindex $argv 0]
set mhz   [expr {[llength $argv] > 1 ? [lindex $argv 1] : 200.0}]
set ::CLK_PERIOD_NS [format %.3f [expr {1000.0 / $mhz}]]

# Source files of rtl.f (comments and blank lines skipped), with their full paths.
proc read_filelist {f} {
    set dir [file dirname $f]
    set files {}
    set fh [open $f r]
    foreach line [split [read $fh] "\n"] {
        set line [string trim $line]
        if {$line eq "" || [string match "//*" $line]} continue
        lappend files [file normalize "$dir/$line"]
    }
    close $fh
    return $files
}

# block -> {top sources constraints}
set blocks [dict create \
    systolic_array [list systolic_array_ooc \
        [list $hw_dir/rtl/gemm/pe.sv \
              $hw_dir/rtl/gemm/systolic_array.sv \
              $script_dir/wrappers/systolic_array_ooc.sv] \
        [list $script_dir/constraints/systolic_array_ooc.xdc]] \
    skew_buffer [list skew_buffer_ooc \
        [list $hw_dir/rtl/gemm/skew_buffer.sv \
              $script_dir/wrappers/skew_buffer_ooc.sv] \
        [list $script_dir/constraints/skew_buffer_ooc.xdc]] \
    array_drain [list array_drain_ooc \
        [list $hw_dir/rtl/gemm/array_drain.sv \
              $script_dir/wrappers/array_drain_ooc.sv] \
        [list $script_dir/constraints/array_drain_ooc.xdc]] \
    rescale_unit [list rescale_unit_ooc \
        [list $hw_dir/rtl/gemm/rescale_unit.sv \
              $script_dir/wrappers/rescale_unit_ooc.sv] \
        [list $script_dir/constraints/rescale_unit_ooc.xdc]] \
    gemm_tile [list gemm_tile_ooc \
        [list $hw_dir/rtl/gemm/pe.sv \
              $hw_dir/rtl/gemm/systolic_array.sv \
              $hw_dir/rtl/gemm/skew_buffer.sv \
              $hw_dir/rtl/gemm/array_drain.sv \
              $hw_dir/rtl/gemm/rescale_unit.sv \
              $hw_dir/rtl/gemm/gemm_tile.sv \
              $script_dir/wrappers/gemm_tile_ooc.sv] \
        [list $script_dir/constraints/gemm_tile_ooc.xdc]] \
    a_buffer [list a_buffer_ooc \
        [list $hw_dir/rtl/mem/a_buffer.sv \
              $script_dir/wrappers/a_buffer_ooc.sv] \
        [list $script_dir/constraints/a_buffer_ooc.xdc]] \
    b_tile_buffer [list b_tile_buffer_ooc \
        [list $hw_dir/rtl/mem/b_tile_buffer.sv \
              $script_dir/wrappers/b_tile_buffer_ooc.sv] \
        [list $script_dir/constraints/b_tile_buffer_ooc.xdc]] \
    gemm_loader [list gemm_loader_ooc \
        [list $hw_dir/rtl/axi/gemm_loader.sv \
              $script_dir/wrappers/gemm_loader_ooc.sv] \
        [list $script_dir/constraints/gemm_loader_ooc.xdc]] \
    out_packer [list out_packer_ooc \
        [list $hw_dir/rtl/common/sync_fifo.sv \
              $hw_dir/rtl/axi/out_packer.sv \
              $script_dir/wrappers/out_packer_ooc.sv] \
        [list $script_dir/constraints/out_packer_ooc.xdc]] \
    gemm_ctrl [list gemm_ctrl_ooc \
        [list $hw_dir/rtl/ctrl/gemm_ctrl.sv \
              $script_dir/wrappers/gemm_ctrl_ooc.sv] \
        [list $script_dir/constraints/gemm_ctrl_ooc.xdc]] \
    axil_regs [list axil_regs_ooc \
        [list $hw_dir/rtl/axi/axil_regs.sv \
              $script_dir/wrappers/axil_regs_ooc.sv] \
        [list $script_dir/constraints/axil_regs_ooc.xdc]] \
    tpu_top [list tpu_top_ooc \
        [concat [read_filelist $hw_dir/rtl/rtl.f] \
              [list $script_dir/wrappers/tpu_top_ooc.sv]] \
        [list $script_dir/constraints/tpu_top_ooc.xdc]] \
    op_row_buffer [list op_row_buffer_ooc \
        [list $hw_dir/rtl/ops/op_row_buffer.sv \
              $script_dir/wrappers/op_row_buffer_ooc.sv] \
        [list $script_dir/constraints/op_row_buffer_ooc.xdc]] \
    recip_unit [list recip_unit_ooc \
        [list $hw_dir/rtl/ops/ops_lut_pkg.sv \
              $hw_dir/rtl/ops/recip_unit.sv \
              $script_dir/wrappers/recip_unit_ooc.sv] \
        [list $script_dir/constraints/recip_unit_ooc.xdc]] \
    rsqrt_unit [list rsqrt_unit_ooc \
        [list $hw_dir/rtl/ops/ops_lut_pkg.sv \
              $hw_dir/rtl/ops/rsqrt_unit.sv \
              $script_dir/wrappers/rsqrt_unit_ooc.sv] \
        [list $script_dir/constraints/rsqrt_unit_ooc.xdc]] \
    gelu_unit [list gelu_unit_ooc \
        [list $hw_dir/rtl/ops/ops_lut_pkg.sv \
              $hw_dir/rtl/common/sync_fifo.sv \
              $hw_dir/rtl/ops/gelu_unit.sv \
              $script_dir/wrappers/gelu_unit_ooc.sv] \
        [list $script_dir/constraints/gelu_unit_ooc.xdc]] \
    quant_unit [list quant_unit_ooc \
        [list $hw_dir/rtl/ops/ops_lut_pkg.sv \
              $hw_dir/rtl/common/sync_fifo.sv \
              $hw_dir/rtl/ops/op_row_buffer.sv \
              $hw_dir/rtl/ops/quant_unit.sv \
              $script_dir/wrappers/quant_unit_ooc.sv] \
        [list $script_dir/constraints/quant_unit_ooc.xdc]] \
    softmax_unit [list softmax_unit_ooc \
        [list $hw_dir/rtl/ops/ops_lut_pkg.sv \
              $hw_dir/rtl/common/sync_fifo.sv \
              $hw_dir/rtl/ops/op_row_buffer.sv \
              $hw_dir/rtl/ops/recip_unit.sv \
              $hw_dir/rtl/ops/softmax_unit.sv \
              $script_dir/wrappers/softmax_unit_ooc.sv] \
        [list $script_dir/constraints/softmax_unit_ooc.xdc]] \
    layernorm_unit [list layernorm_unit_ooc \
        [list $hw_dir/rtl/ops/ops_lut_pkg.sv \
              $hw_dir/rtl/common/sync_fifo.sv \
              $hw_dir/rtl/ops/op_row_buffer.sv \
              $hw_dir/rtl/ops/rsqrt_unit.sv \
              $hw_dir/rtl/ops/layernorm_unit.sv \
              $script_dir/wrappers/layernorm_unit_ooc.sv] \
        [list $script_dir/constraints/layernorm_unit_ooc.xdc]] \
    op_engine [list op_engine_ooc \
        [list $hw_dir/rtl/ops/ops_lut_pkg.sv \
              $hw_dir/rtl/common/sync_fifo.sv \
              $hw_dir/rtl/ops/op_row_buffer.sv \
              $hw_dir/rtl/ops/recip_unit.sv \
              $hw_dir/rtl/ops/rsqrt_unit.sv \
              $hw_dir/rtl/ops/gelu_unit.sv \
              $hw_dir/rtl/ops/quant_unit.sv \
              $hw_dir/rtl/ops/softmax_unit.sv \
              $hw_dir/rtl/ops/layernorm_unit.sv \
              $hw_dir/rtl/ops/op_engine.sv \
              $script_dir/wrappers/op_engine_ooc.sv] \
        [list $script_dir/constraints/op_engine_ooc.xdc]] \
    sync_fifo [list sync_fifo_ooc \
        [list $hw_dir/rtl/common/sync_fifo.sv \
              $script_dir/wrappers/sync_fifo_ooc.sv] \
        [list $script_dir/constraints/sync_fifo_ooc.xdc]] \
]
if {![dict exists $blocks $block]} {
    error "Unknown block '$block'. Known: [dict keys $blocks]"
}
lassign [dict get $blocks $block] top sources xdcs

set build_dir  "$script_dir/build/$block"
set report_dir "$script_dir/reports/$block"
file mkdir $build_dir $report_dir

set_part $part
read_verilog -sv $sources
foreach x $xdcs { read_xdc -mode out_of_context $x }

synth_design -top $top -part $part -mode out_of_context
write_checkpoint -force $build_dir/post_synth.dcp
report_utilization -file $build_dir/utilization_synth.rpt

opt_design
place_design
phys_opt_design
route_design
write_checkpoint -force $build_dir/post_route.dcp

report_timing_summary -max_paths 10 -report_unconstrained -warn_on_violation \
    -file $report_dir/timing_target.rpt
report_utilization -file $report_dir/utilization.rpt
report_utilization -hierarchical -hierarchical_depth 3 -file $report_dir/utilization_hier.rpt
report_methodology -file $build_dir/methodology.rpt

puts "DONE block=$block top=$top clock=${mhz}MHz period=${::CLK_PERIOD_NS}ns"
