# xsim waveform layout for skew_* tests. Everything is logged; drag in more from Scope.
log_wave -recursive *
set tb /testbench
add_wave_divider {Control}
add_wave $tb/clk $tb/skew_rst_n $tb/skew_step_en
add_wave_divider {Input beat}
add_wave -radix unsigned $tb/skew_in_data
add_wave $tb/skew_in_valid
add_wave_divider {Skewed output}
add_wave -radix unsigned $tb/skew_out_data
add_wave $tb/skew_out_valid
add_wave $tb/errors
run all
