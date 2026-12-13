// AX1: after reset every register reads its reset value (VERSION reads the parameter),
// unmapped addresses read 0, outputs are idle.
task automatic ax_reset_test();
    ax_reset();
    ax_expect(AX_CTRL, 0); ax_expect(AX_STATUS, 0); ax_expect(AX_DIM_K, 0);
    ax_expect(AX_DIM_MT, 0); ax_expect(AX_DIM_NT, 0); ax_expect(AX_BATCH, 0);
    ax_expect(AX_CYCLES, 0); ax_expect(AX_VERSION_A, AX_VERSION);
    ax_expect(AX_OP, 0); ax_expect(AX_OP_LEN, 0); ax_expect(AX_OP_ROWS, 0);
    for (int a = 8'h2C; a < 8'h40; a += 4) ax_expect(6'(a), 0, "unmapped");
    // registers keep no value across reset
    ax_write(AX_DIM_K, 100); ax_write(AX_CTRL, 4);
    ax_reset();
    ax_expect(AX_DIM_K, 0); ax_expect(AX_CTRL, 0);
endtask
