// Reset: registers at their reset values, VERSION, idle streams; then one small job.
task automatic top_reset_test();
    top_reset();
    ax_expect(AX_STATUS, 0); ax_expect(AX_DIM_K, 0); ax_expect(AX_CYCLES, 0);
    ax_expect(AX_VERSION_A, TOP_VERSION, "VERSION");
    ax_expect(AX_CTRL, 4, "IRQ_EN");
    gc_make_job(5, 1, 1, 1);
    top_run();
endtask
