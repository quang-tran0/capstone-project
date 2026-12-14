# KV260 system: Zynq UltraScale+ PS + axi_dma + tpu_top (spec, section "Block Design").
#
#   vivado -mode batch -source hw/bd/build_system.tcl [-tclargs <clock_mhz> [jobs]]
#
# Builds the block design, runs synthesis, place-and-route and the bitstream, then writes
#   hw/bd/out/tpu_system.bit, hw/bd/out/tpu_system.xsa   (hardware for xsdb / Vitis)
# and the reports required by CLAUDE.md to hw/synth/reports/system/:
#   timing_target.rpt   report_timing_summary after route (setup, hold, pulse width)
#   utilization.rpt     report_utilization after route (flat), utilization_hier.rpt
#   run_info.txt        OS, CPU, Vivado version, commit of the run (hw/synth/run_info.tcl)
# The Vivado project goes to hw/bd/build/ (ignored by git).
#
# Address map (PS view):
#   0xA000_0000  tpu_top AXI4-Lite registers (64 KiB)
#   0xA001_0000  axi_dma registers (64 KiB)
# The DMA masters reach DDR through S_AXI_HP0_FPD.
#
# Clock: the PS reference is 33.333 MHz and its PLLs run at 1500 / 1066.67 / 1333.33 MHz, so
# no PS divider gives 200 MHz (the nearest is 187.5). pl_clk0 is set to 100 MHz (IOPLL / 15)
# and an MMCM in the PL makes the 200.000 MHz design clock; it does not depend on the PS PLL
# settings of whatever boot firmware runs (JTAG, or PYNQ on Kria Ubuntu later).

set script_dir [file dirname [file normalize [info script]]]
set hw_dir     [file normalize "$script_dir/.."]
set part       xck26-sfvc784-2LV-c
set mhz        [expr {[llength $argv] > 0 ? [lindex $argv 0] : 200}]
set jobs       [expr {[llength $argv] > 1 ? [lindex $argv 1] : 8}]

set build_dir  "$script_dir/build"
set out_dir    "$script_dir/out"
set report_dir "$hw_dir/synth/reports/system"
file delete -force $build_dir
file mkdir $build_dir $out_dir $report_dir

# ---------------- project ----------------
create_project tpu_system $build_dir -part $part
set_property board_part xilinx.com:kv260_som:part0:1.4 [current_project]
set_property board_connections {som240_1_connector xilinx.com:kv260_carrier:som240_1_connector:1.3} [current_project]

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
set rtl [read_filelist $hw_dir/rtl/rtl.f]
add_files -norecurse $rtl
set_property file_type SystemVerilog [get_files $rtl]
# [list ...]: Vivado splits a plain string argument at spaces (the checkout path has one).
add_files -norecurse [list $script_dir/tpu_top_bd.v]
update_compile_order -fileset sources_1

# ---------------- block design ----------------
create_bd_design system

set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e ps]
apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e -config {apply_board_preset "1"} $ps
set_property -dict [list \
    CONFIG.PSU__USE__M_AXI_GP0 1 \
    CONFIG.PSU__MAXIGP0__DATA_WIDTH 32 \
    CONFIG.PSU__USE__M_AXI_GP1 0 \
    CONFIG.PSU__USE__M_AXI_GP2 0 \
    CONFIG.PSU__USE__S_AXI_GP2 1 \
    CONFIG.PSU__SAXIGP2__DATA_WIDTH 128 \
    CONFIG.PSU__USE__IRQ0 1 \
    CONFIG.PSU__FPGA_PL0_ENABLE 1 \
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ 100 \
] $ps

set mmcm [create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz mmcm]
set_property -dict [list \
    CONFIG.PRIM_SOURCE Global_buffer \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ $mhz \
    CONFIG.USE_RESET true \
    CONFIG.RESET_TYPE ACTIVE_LOW \
    CONFIG.USE_LOCKED true \
] $mmcm

set rst [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset rst]

set dma [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma dma]
set_property -dict [list \
    CONFIG.c_include_sg 0 \
    CONFIG.c_sg_length_width 26 \
    CONFIG.c_addr_width 32 \
    CONFIG.c_m_axi_mm2s_data_width 128 \
    CONFIG.c_m_axis_mm2s_tdata_width 128 \
    CONFIG.c_mm2s_burst_size 64 \
    CONFIG.c_m_axi_s2mm_data_width 128 \
    CONFIG.c_s_axis_s2mm_tdata_width 128 \
    CONFIG.c_s2mm_burst_size 64 \
] $dma

set tpu [create_bd_cell -type module -reference tpu_top_bd tpu]

set ctrl_ic [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect ctrl_ic]
set_property -dict [list CONFIG.NUM_SI 1 CONFIG.NUM_MI 2] $ctrl_ic
set data_ic [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect data_ic]
set_property -dict [list CONFIG.NUM_SI 2 CONFIG.NUM_MI 1] $data_ic

set irqs [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat irqs]
set_property CONFIG.NUM_PORTS 3 $irqs

# clock and reset
connect_bd_net [get_bd_pins ps/pl_clk0] [get_bd_pins mmcm/clk_in1]
connect_bd_net [get_bd_pins ps/pl_resetn0] [get_bd_pins mmcm/resetn]
connect_bd_net [get_bd_pins mmcm/locked] [get_bd_pins rst/dcm_locked]
set clk [get_bd_pins mmcm/clk_out1]
connect_bd_net $clk \
    [get_bd_pins ps/maxihpm0_fpd_aclk] [get_bd_pins ps/saxihp0_fpd_aclk] \
    [get_bd_pins rst/slowest_sync_clk] \
    [get_bd_pins dma/s_axi_lite_aclk] [get_bd_pins dma/m_axi_mm2s_aclk] \
    [get_bd_pins dma/m_axi_s2mm_aclk] \
    [get_bd_pins tpu/clk] [get_bd_pins ctrl_ic/aclk] [get_bd_pins data_ic/aclk]
connect_bd_net [get_bd_pins ps/pl_resetn0] [get_bd_pins rst/ext_reset_in]
connect_bd_net [get_bd_pins rst/peripheral_aresetn] \
    [get_bd_pins dma/axi_resetn] [get_bd_pins tpu/rst_n]
connect_bd_net [get_bd_pins rst/interconnect_aresetn] \
    [get_bd_pins ctrl_ic/aresetn] [get_bd_pins data_ic/aresetn]

# control path
connect_bd_intf_net [get_bd_intf_pins ps/M_AXI_HPM0_FPD] [get_bd_intf_pins ctrl_ic/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins ctrl_ic/M00_AXI] [get_bd_intf_pins tpu/s_axil]
connect_bd_intf_net [get_bd_intf_pins ctrl_ic/M01_AXI] [get_bd_intf_pins dma/S_AXI_LITE]

# data path
connect_bd_intf_net [get_bd_intf_pins dma/M_AXIS_MM2S] [get_bd_intf_pins tpu/s_axis]
connect_bd_intf_net [get_bd_intf_pins tpu/m_axis] [get_bd_intf_pins dma/S_AXIS_S2MM]
connect_bd_intf_net [get_bd_intf_pins dma/M_AXI_MM2S] [get_bd_intf_pins data_ic/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins dma/M_AXI_S2MM] [get_bd_intf_pins data_ic/S01_AXI]
connect_bd_intf_net [get_bd_intf_pins data_ic/M00_AXI] [get_bd_intf_pins ps/S_AXI_HP0_FPD]

# interrupts: [0] DMA MM2S, [1] DMA S2MM, [2] tpu_top job done
connect_bd_net [get_bd_pins dma/mm2s_introut] [get_bd_pins irqs/In0]
connect_bd_net [get_bd_pins dma/s2mm_introut] [get_bd_pins irqs/In1]
connect_bd_net [get_bd_pins tpu/irq]          [get_bd_pins irqs/In2]
connect_bd_net [get_bd_pins irqs/dout]        [get_bd_pins ps/pl_ps_irq0]

# addresses
assign_bd_address -target_address_space /ps/Data -offset 0xA0000000 -range 64K \
    [get_bd_addr_segs tpu/s_axil/reg0]
assign_bd_address -target_address_space /ps/Data -offset 0xA0010000 -range 64K \
    [get_bd_addr_segs dma/S_AXI_LITE/Reg]
assign_bd_address
puts "---- address map ----"
foreach seg [get_bd_addr_segs -of_objects [get_bd_addr_spaces]] {
    puts [format "%-50s 0x%s %s" $seg [get_property OFFSET $seg] [get_property RANGE $seg]]
}

validate_bd_design
save_bd_design
set bd_file [get_files system.bd]
generate_target all $bd_file
make_wrapper -files $bd_file -top
add_files -norecurse [list $build_dir/tpu_system.gen/sources_1/bd/system/hdl/system_wrapper.v]
set_property top system_wrapper [current_fileset]
update_compile_order -fileset sources_1

# ---------------- implementation ----------------
launch_runs synth_1 -jobs $jobs
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} { error "synthesis failed" }

launch_runs impl_1 -to_step write_bitstream -jobs $jobs
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] ne "100%"} { error "implementation failed" }

open_run impl_1
# The design clock must be the target clock, not whatever the dividers could make.
set design_clk [get_clocks -of_objects [get_pins -hier -filter {NAME =~ */mmcm/inst/*clk_out1}]]
set period [get_property PERIOD [lindex $design_clk 0]]
puts "design clock [lindex $design_clk 0]: $period ns"
if {abs($period - 1000.0 / $mhz) > 0.001} {   ;# the PS reference is 33.333 MHz, not 100/3
    error "design clock is $period ns, target [expr {1000.0 / $mhz}] ns"
}
report_timing_summary -max_paths 10 -report_unconstrained -warn_on_violation \
    -file $report_dir/timing_target.rpt
report_utilization -file $report_dir/utilization.rpt
report_utilization -hierarchical -hierarchical_depth 3 -file $report_dir/utilization_hier.rpt
source $hw_dir/synth/run_info.tcl   ;# a plain variable: Vivado source keeps the braces of [list]
write_run_info $report_dir/run_info.txt [file normalize "$hw_dir/.."] \
    "run:       hw/bd/build_system.tcl ${mhz} MHz, $jobs jobs (complete block design)"

file copy -force [lindex [glob $build_dir/tpu_system.runs/impl_1/*.bit] 0] $out_dir/tpu_system.bit
write_hw_platform -fixed -include_bit -force -file $out_dir/tpu_system.xsa
puts "Wrote $out_dir/tpu_system.bit and $out_dir/tpu_system.xsa"
