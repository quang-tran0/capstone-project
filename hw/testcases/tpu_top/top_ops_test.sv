// T21, OE1-OE7 at the top level: operator jobs programmed as the PS does (OP, OP_LEN,
// OP_ROWS, CTRL.START), streamed through s_axis / m_axis and checked beat by beat against
// the SV models of op_engine/oe_common.sv; STATUS (DONE, OVERFLOW, PROTO_ERR), irq and
// CYCLES after each job. Between them: a GEMM job with OP = 0 (the streams switch back),
// a START with a reserved OP (ignored), a tlast error, and a soft reset during an
// operator job.
task automatic top_op_run(input logic [2:0] op, input int len, input int rows,
                          input int valid_pct = 100, input int ready_pct = 100,
                          input int tlast_at = -1, input bit expect_proto = 0);
    int idx = 0, got = 0, cycle = 0, limit;
    bit taken_in = 0;
    oe_exp_t e;
    logic [31:0] st, cyc;
    limit = 60 * (oe_stream.size() + oe_expect.size()) + 400 * rows + 20000;
    ax_write(AX_OP, op); ax_write(AX_OP_LEN, len); ax_write(AX_OP_ROWS, rows);
    ax_write(AX_CTRL, 32'h5);
    ax_expect(AX_STATUS, 1, "BUSY after START");
    @(negedge clk);
    while (got < oe_expect.size()) begin
        // AXI4-Stream: once raised, tvalid holds until the beat is taken
        if (!top_tvalid || taken_in)
            top_tvalid = (idx < oe_stream.size()) && ($urandom_range(1, 100) <= valid_pct);
        top_tdata  = (idx < oe_stream.size()) ? oe_stream[idx].data : '0;
        top_tlast  = (tlast_at < 0) ? ((idx < oe_stream.size()) ? oe_stream[idx].last : 1'b0)
                                    : (idx == tlast_at);
        top_m_tready = ($urandom_range(1, 100) <= ready_pct);
        #1;
        taken_in = top_tvalid && top_tready;
        if (taken_in) idx++;
        if (top_m_tvalid && top_m_tready) begin
            e = oe_expect[got];
            if (((top_m_tdata ^ e.data) & e.care) !== '0 || top_m_tlast !== e.last)
                tb_error($sformatf("%s beat %0d: %h tlast %b, expected %h %b", oe_op_name(op),
                                   got, top_m_tdata, top_m_tlast, e.data, e.last));
            got++;
        end
        @(negedge clk);
        cycle++;
        if (cycle > limit) begin
            tb_error($sformatf("%s job stuck: %0d of %0d beats in, %0d of %0d out", oe_op_name(op),
                               idx, oe_stream.size(), got, oe_expect.size()));
            break;
        end
    end
    top_tvalid = 0; top_m_tready = 0;
    repeat (2) @(negedge clk);
    if (top_irq !== 1'b1) tb_error("irq not set after the last beat");
    if (top_m_tvalid !== 1'b0) tb_error("beat left after the last one");
    ax_read(AX_STATUS, st);
    if (st[1:0] !== 2'b10) tb_error($sformatf("STATUS 0x%0h: DONE = 1, BUSY = 0 expected", st));
    if (st[2] !== oe_any_ovf) tb_error($sformatf("STATUS.OVERFLOW = %b, expected %b", st[2], oe_any_ovf));
    if (st[3] !== expect_proto) tb_error($sformatf("STATUS.PROTO_ERR = %b, expected %b", st[3], expect_proto));
    ax_write(AX_STATUS, 32'hE);
    #1;
    if (top_irq !== 1'b0) tb_error("irq still set after DONE was cleared");
    ax_read(AX_CYCLES, cyc);
    if (cyc == 0 || cyc > cycle + 20) tb_error($sformatf("CYCLES = %0d for a job of about %0d cycles", cyc, cycle));
endtask

task automatic top_ops_test();
    logic [31:0] st;
    top_reset();
    for (int op = 1; op <= 4; op++) begin
        int len = (op == 2) ? 384 : (op == 3) ? 77 : 130;
        oe_random_job(3'(op), len, 3);
        top_op_run(3'(op), len, 3, 80, 80);
    end
    // back to GEMM
    ax_write(AX_OP, 0);
    gc_make_job(9, 2, 1, 1);
    top_run(80, 80);
    // reserved OP: START ignored
    ax_write(AX_OP, 6);
    ax_write(AX_CTRL, 32'h5);
    repeat (5) @(negedge clk);
    ax_read(AX_STATUS, st);
    if (st !== 0) tb_error($sformatf("STATUS 0x%0h after START with a reserved OP", st));
    if (top_tready !== 1'b0 || top_irq !== 1'b0) tb_error("reserved OP: s_tready or irq set");
    // overflow and tlast error
    oe_random_job(OE_QUANT, 24, 4, 1);
    top_op_run(OE_QUANT, 24, 4, 70, 70);
    oe_random_job(OE_SOFTMAX, 24, 2);
    top_op_run(OE_SOFTMAX, 24, 2, 100, 100, 3, 1);
    // soft reset in the middle of a LayerNorm job, then a GELU job and a GEMM job
    oe_random_job(OE_LN, 384, 4);
    ax_write(AX_OP, OE_LN); ax_write(AX_OP_LEN, 384); ax_write(AX_OP_ROWS, 4);
    ax_write(AX_CTRL, 32'h5);
    @(negedge clk);
    for (int idx = 0; idx < 300; ) begin
        top_tvalid = 1; top_tdata = oe_stream[idx].data; top_tlast = 0; top_m_tready = 1;
        #1; if (top_tready) idx++;
        @(negedge clk);
    end
    top_tvalid = 0; top_m_tready = 0;
    ax_write(AX_CTRL, 32'h6);
    repeat (3) @(negedge clk);
    ax_expect(AX_STATUS, 0, "after SOFT_RESET");
    ax_expect(AX_OP, OE_LN, "OP kept");
    if (top_m_tvalid !== 1'b0 || top_tready !== 1'b0 || top_irq !== 1'b0)
        tb_error("stream or irq active after SOFT_RESET");
    oe_random_job(OE_GELU, 64, 5);
    top_op_run(OE_GELU, 64, 5, 90, 90);
    ax_write(AX_OP, 0);
    gc_make_job(7, 1, 2, 2);
    top_run();
endtask
