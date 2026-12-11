// OP1: reset clears the FIFO, the row register and the job; no beat of the interrupted
// job comes out, and the next job runs normally.
task automatic op_reset_test();
    op_reset();
    @(negedge clk);
    op_dim_mt = 1; op_dim_nt = 1; op_dim_batch = 1; op_start = 1;
    @(negedge clk);
    op_start = 0;
    for (int r = 0; r < 5; r++) begin       // 5 rows into the FIFO, nothing read
        op_in_valid = 1; op_in_last = 0;
        do @(negedge clk); while (!op_in_ready);
    end
    op_in_valid = 0;
    repeat (20) @(negedge clk);
    if (op_tvalid !== 1'b1) tb_error("no beat waiting before the reset");
    op_reset();
    repeat (3) @(negedge clk);
    if (op_tvalid !== 1'b0 || op_busy !== 1'b0) tb_error("beat or job left after reset");
    op_run(1, 1, 1);
endtask
