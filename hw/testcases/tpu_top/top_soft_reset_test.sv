// CTRL.SOFT_RESET in the middle of a job aborts it: streams idle, BUSY = 0, no irq; the
// dimension registers and IRQ_EN keep their values, and the next job runs normally.
task automatic top_soft_reset_test();
    top_reset();
    gc_make_job(12, 2, 2, 1);
    ax_write(AX_DIM_K, gc_k); ax_write(AX_DIM_MT, gc_mt); ax_write(AX_DIM_NT, gc_nt);
    ax_write(AX_BATCH, gc_batch);
    ax_write(AX_CTRL, 32'h5);
    @(negedge clk);
    for (int idx = 0; idx < gc_stream.size() * 3 / 4; ) begin
        top_tvalid = 1; top_tdata = gc_stream[idx].data; top_tlast = gc_stream[idx].last;
        #1; if (top_tready) idx++;
        @(negedge clk);
    end
    top_tvalid = 0;
    repeat (100) @(negedge clk);
    ax_write(AX_CTRL, 32'h6);                    // SOFT_RESET, keep IRQ_EN
    repeat (3) @(negedge clk);
    ax_expect(AX_STATUS, 0, "after SOFT_RESET");
    ax_expect(AX_DIM_K, gc_k, "DIM_K kept"); ax_expect(AX_CTRL, 4, "IRQ_EN kept");
    if (top_m_tvalid !== 1'b0 || top_tready !== 1'b0 || top_irq !== 1'b0)
        tb_error("stream or irq active after SOFT_RESET");
    gc_make_job(7, 2, 2, 2);
    top_run();
endtask
