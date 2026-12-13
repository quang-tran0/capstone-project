// AX2, AX3: dimension and operator registers keep the written value in their field, reserved bits read
// 0, wstrb selects bytes, writes are ignored while BUSY = 1 and to RO / unmapped
// addresses; the outputs follow the registers.
task automatic ax_rw_test();
    logic [31:0] d;
    ax_reset();
    ax_write(AX_DIM_K, 32'hFFFF_FFFF);  ax_expect(AX_DIM_K, 32'h7FF, "reserved bits");
    ax_write(AX_DIM_MT, 32'hFFFF_FFFF); ax_expect(AX_DIM_MT, 32'hF);
    ax_write(AX_DIM_NT, 32'hFFFF_FFFF); ax_expect(AX_DIM_NT, 32'h7F);
    ax_write(AX_BATCH, 32'hFFFF_FFFF);  ax_expect(AX_BATCH, 32'hF);
    ax_write(AX_OP, 32'hFFFF_FFFF);     ax_expect(AX_OP, 32'h7);
    ax_write(AX_OP_LEN, 32'hFFFF_FFFF); ax_expect(AX_OP_LEN, 32'h7FF);
    ax_write(AX_OP_ROWS, 32'hFFFF_FFFF); ax_expect(AX_OP_ROWS, 32'hFFFF);
    ax_write(AX_OP, 3); ax_write(AX_OP_LEN, 1536); ax_write(AX_OP_ROWS, 1536);
    ax_expect(AX_OP, 3); ax_expect(AX_OP_LEN, 1536); ax_expect(AX_OP_ROWS, 1536);
    if (ax_op !== 3 || ax_op_len !== 1536 || ax_op_rows !== 1536)
        tb_error("operator outputs do not follow the registers");
    ax_write(AX_OP_ROWS, 32'h0000_AB00, 4'b0010); ax_expect(AX_OP_ROWS, 32'hAB00, "wstrb byte 1");
    ax_write(AX_DIM_K, 384); ax_write(AX_DIM_MT, 8); ax_write(AX_DIM_NT, 72); ax_write(AX_BATCH, 12);
    ax_expect(AX_DIM_K, 384); ax_expect(AX_DIM_MT, 8); ax_expect(AX_DIM_NT, 72); ax_expect(AX_BATCH, 12);
    if (ax_dim_k !== 384 || ax_dim_mt !== 8 || ax_dim_nt !== 72 || ax_dim_batch !== 12)
        tb_error("dimension outputs do not follow the registers");
    // byte strobes: only byte 1 of DIM_K (bits 10:8)
    ax_write(AX_DIM_K, 32'h0000_0500, 4'b0010); ax_expect(AX_DIM_K, 32'h580, "wstrb byte 1");
    ax_write(AX_DIM_K, 32'h0000_0013, 4'b0001); ax_expect(AX_DIM_K, 32'h513, "wstrb byte 0");
    ax_write(AX_DIM_K, 32'hFFFF_FFFF, 4'b0000); ax_expect(AX_DIM_K, 32'h513, "wstrb none");
    // BUSY = 1: dimension writes ignored
    ax_busy = 1;
    ax_write(AX_DIM_K, 7); ax_write(AX_DIM_MT, 1); ax_write(AX_DIM_NT, 2); ax_write(AX_BATCH, 3);
    ax_write(AX_OP, 1); ax_write(AX_OP_LEN, 2); ax_write(AX_OP_ROWS, 3);
    ax_expect(AX_OP, 3, "busy"); ax_expect(AX_OP_LEN, 1536, "busy");
    ax_expect(AX_OP_ROWS, 32'hAB00, "busy");
    ax_expect(AX_DIM_K, 32'h513, "busy"); ax_expect(AX_DIM_MT, 8, "busy");
    ax_expect(AX_DIM_NT, 72, "busy"); ax_expect(AX_BATCH, 12, "busy");
    ax_busy = 0;
    // RO and unmapped (CYCLES counted while BUSY was 1 above; it must not change now)
    ax_read(AX_CYCLES, d);
    ax_write(AX_CYCLES, 32'h1234); ax_write(AX_VERSION_A, 0); ax_write(6'h2C, 32'hFFFF_FFFF);
    ax_expect(AX_CYCLES, d, "RO"); ax_expect(AX_VERSION_A, AX_VERSION, "RO");
    ax_expect(6'h2C, 0, "unmapped");
endtask
