# xsim waveform layout for fifo_* tests. Everything is logged; drag in more from Scope.
log_wave -recursive *
set tb /testbench
add_wave_divider {Control}
add_wave $tb/clk $tb/fifo_rst_n
add_wave_divider {Write / read}
add_wave $tb/fifo_wr_en
add_wave -radix hex $tb/fifo_wr_data
add_wave $tb/fifo_rd_en
add_wave -radix hex $tb/fifo_rd_data
add_wave_divider {Status}
add_wave $tb/fifo_full $tb/fifo_empty
add_wave -radix unsigned $tb/fifo_level
add_wave -radix unsigned $tb/u_sync_fifo/wr_ptr $tb/u_sync_fifo/rd_ptr
add_wave $tb/errors
run all
