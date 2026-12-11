// OP7: rows are taken one per cycle while the Output FIFO has room: with m_tready = 0 a
// whole tile (16 rows) is taken in 16 consecutive cycles, then in_ready falls. With
// in_valid = 1 and m_tready = 1 the stream carries one beat per cycle: the beats of a
// 4-tile job (256 beats) leave in 256 consecutive cycles.
task automatic op_throughput_test();
    int taken = 0;
    op_reset();
    op_tready = 0;
    for (int c = 0; c < 20; c++) begin
        op_in_valid = 1; op_in_last = 0;
        #1;
        if (c < 16 && !op_in_ready) tb_error($sformatf("in_ready = 0 after %0d rows", c));
        if (c >= 16 && op_in_ready) tb_error("in_ready = 1 with 16 rows stored");
        if (op_in_ready) taken++;
        @(negedge clk);
    end
    op_in_valid = 0;
    if (taken != 16) tb_error($sformatf("%0d rows taken, expected 16", taken));
    op_reset();
    op_run(2, 2, 1);
    if (op_cycles_last - op_cycles_first != 2 * 2 * 64 - 1)
        tb_error($sformatf("256 beats took %0d cycles", op_cycles_last - op_cycles_first + 1));
endtask
