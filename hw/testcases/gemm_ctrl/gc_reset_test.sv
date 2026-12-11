// GC1: reset in the middle of a job (input half sent, results waiting) returns every
// block to idle; the next job runs normally.
task automatic gc_reset_test();
    gc_reset();
    gc_make_job(10, 2, 2, 1);
    @(negedge clk);
    gc_dim_k = gc_k; gc_dim_mt = gc_mt; gc_dim_nt = gc_nt; gc_dim_batch = gc_batch;
    gc_start = 1;
    @(negedge clk);
    gc_start = 0;
    for (int idx = 0; idx < gc_stream.size() * 3 / 4; ) begin
        gc_tvalid = 1; gc_tdata = gc_stream[idx].data; gc_tlast = gc_stream[idx].last;
        #1; if (gc_tready) idx++;
        @(negedge clk);
    end
    gc_tvalid = 0;
    repeat (200) @(negedge clk);
    gc_reset();
    repeat (3) @(negedge clk);
    if (gc_busy || gc_ld_busy || gc_op_busy || gc_tile_busy || gc_tile_valid || gc_m_tvalid)
        tb_error("a block is not idle after reset");
    gc_make_job(7, 2, 2, 2);
    gc_run();
endtask
