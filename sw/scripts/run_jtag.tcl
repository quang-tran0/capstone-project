# Load the KV260 over JTAG without an SD card: reset, PS init, bitstream, runner.
#
#   xsdb sw/scripts/run_jtag.tcl                      (make -C sw run)
#
# Inputs: hw/bd/out/tpu_system.xsa (from hw/bd/build_system.tcl) and
# sw/build/tpu_runner.elf (make -C sw). The flow is the one Vitis uses for a bare-metal
# debug session in any boot mode: system reset, bitstream, psu_init from the XSA, PS-PL
# isolation removal, then the ELF on A53 core 0. The runner prints on /dev/ttyUSB1.
#
# Can also be sourced by sw/host/tpu_jtag.py (with ::tpu_no_autorun set), which then calls
# tpu_load.

set _tpu_sw_dir [file dirname [file dirname [file normalize [info script]]]]

proc tpu_load {{xsa ""} {elf ""}} {
    global _tpu_sw_dir
    set root [file dirname $_tpu_sw_dir]
    # TPU_XSA selects another build, e.g. hw/bd/out_ops/tpu_system.xsa (with the operator engine)
    if {$xsa eq "" && [info exists ::env(TPU_XSA)]} { set xsa $::env(TPU_XSA) }
    if {$xsa eq ""} { set xsa "$root/hw/bd/out/tpu_system.xsa" }
    if {$elf eq ""} { set elf "$_tpu_sw_dir/build/tpu_runner.elf" }
    foreach f [list $xsa $elf] {
        if {![file exists $f]} { error "missing $f" }
    }

    # psu_init.tcl and the bitstream from the XSA (a zip file).
    set hw_dir "$_tpu_sw_dir/build/hw"
    file mkdir $hw_dir
    exec unzip -o -q $xsa -d $hw_dir
    set bit [lindex [glob $hw_dir/*.bit] 0]

    if {[catch {targets}]} { connect }
    targets -set -nocase -filter {name =~ "APU*"}
    rst -system
    after 3000
    targets -set -nocase -filter {name =~ "PSU*"}
    puts "programming $bit"
    fpga -file $bit

    targets -set -nocase -filter {name =~ "APU*"}
    loadhw -hw $xsa -mem-ranges [list {0x80000000 0xbfffffff} {0x400000000 0x5ffffffff} \
                                      {0x1000000000 0x7fffffffff}] -regs
    configparams force-mem-access 1
    targets -set -nocase -filter {name =~ "*A53*#0"}
    rst -processor
    uplevel #0 [list source $hw_dir/psu_init.tcl]   ;# its tables are globals
    uplevel #0 psu_init
    after 1000
    uplevel #0 psu_ps_pl_isolation_removal
    after 1000
    uplevel #0 psu_ps_pl_reset_config
    catch {uplevel #0 psu_protection}

    targets -set -nocase -filter {name =~ "*A53*#0"}
    rst -processor
    puts "loading $elf"
    dow $elf
    configparams force-mem-access 0
    con
    puts "runner started on A53 #0"
}

# Only the runner on A53 #0 (bitstream, PS setup and DDR content kept).
proc tpu_load_runner {{elf ""}} {
    global _tpu_sw_dir
    if {$elf eq ""} { set elf "$_tpu_sw_dir/build/tpu_runner.elf" }
    if {[catch {targets}]} { connect }
    targets -set -nocase -filter {name =~ "*A53*#0"}
    catch {stop}
    rst -processor
    dow $elf
    con
    puts "runner reloaded on A53 #0"
}

# Run directly; the host tool sets ::tpu_no_autorun before sourcing this file.
if {![info exists ::tpu_no_autorun]} {
    tpu_load
}
