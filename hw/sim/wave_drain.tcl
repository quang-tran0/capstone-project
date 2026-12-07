# xsim waveform layout for drain_* tests. Everything is logged; drag in more from Scope.
log_wave -recursive *
set tb /testbench
add_wave_divider {Control}
add_wave $tb/clk $tb/drain_rst_n $tb/drain_start $tb/drain_busy
add_wave -radix unsigned $tb/u_array_drain/row
add_wave_divider {Output}
add_wave $tb/drain_out_valid $tb/drain_out_ready
add_wave -radix unsigned $tb/drain_out_row
add_wave $tb/drain_out_last
add_wave -radix signed $tb/drain_out_data
add_wave $tb/errors
run all
