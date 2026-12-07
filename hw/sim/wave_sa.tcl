# xsim waveform layout for sa_* tests. Everything is logged; drag in more
# (e.g. a single PE under u_systolic_array) from the Scope panel.
log_wave -recursive *
set tb /testbench
set dut $tb/u_systolic_array
add_wave_divider {Control}
add_wave $tb/clk $tb/sa_rst_n $tb/sa_step_en $tb/sa_acc_clear
add_wave_divider {Array inputs (already skewed)}
add_wave -radix dec $tb/sa_a_in
add_wave -radix bin $tb/sa_a_valid_in
add_wave -radix dec $tb/sa_b_in
add_wave -radix bin $tb/sa_b_valid_in
add_wave_divider {Mesh links: a_link[r][c] enters PE(r,c) from the left, b_link[r][c] from above}
add_wave -radix dec $dut/a_link
add_wave -radix bin $dut/av_link
add_wave -radix dec $dut/b_link
add_wave -radix bin $dut/bv_link
add_wave_divider {Results: acc_out[r][c] vs expected}
add_wave -radix dec $tb/sa_acc_out $tb/sa_expected
add_wave $tb/errors
run all
