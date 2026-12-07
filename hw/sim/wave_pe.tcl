# xsim waveform layout for pe_* tests. Everything is logged; drag in more from Scope.
log_wave -recursive *
set tb /testbench
add_wave_divider {Control}
add_wave $tb/clk $tb/pe_rst_n $tb/pe_step_en $tb/pe_acc_clear
add_wave_divider {Inputs}
add_wave -radix dec $tb/pe_a_in $tb/pe_b_in
add_wave $tb/pe_a_valid_in $tb/pe_b_valid_in
add_wave_divider {Outputs vs model}
add_wave -radix dec $tb/pe_a_out $tb/pe_b_out
add_wave $tb/pe_a_valid_out $tb/pe_b_valid_out
add_wave -radix dec $tb/pe_acc_out $tb/pe_ref_acc
add_wave $tb/errors
run all
