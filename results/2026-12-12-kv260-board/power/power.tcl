set d {}
open_checkpoint $d/hw/bd/build/tpu_system.runs/impl_1/system_wrapper_routed.dcp
report_power -file $d/temp/board_run/power/power_default.rpt
report_power -hierarchical_depth 4 -file $d/temp/board_run/power/power_default_hier.rpt
foreach r {25 50} {
    reset_switching_activity -all
    set_switching_activity -default_toggle_rate $r -default_static_probability 0.5
    report_power -file $d/temp/board_run/power/power_toggle$r.rpt
}
puts POWER_DONE
