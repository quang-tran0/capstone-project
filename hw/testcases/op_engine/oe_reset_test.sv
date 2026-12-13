// OE1: reset leaves the engine idle (busy, done, overflow, proto_err, s_tready, m_tvalid 0);
// reset in the middle of a job empties it, and the next job is correct.
task automatic oe_reset_test();
    oe_reset();
    oe_random_job(OE_QUANT, 64, 3);
    oe_run(OE_QUANT, 64, 3);
    // start a LayerNorm job and reset it half way
    oe_random_job(OE_LN, 384, 4);
    @(negedge clk);
    oe_op = OE_LN; oe_len = 384; oe_rows = 4; oe_start = 1;
    @(negedge clk);
    oe_start = 0;
    for (int i = 0; i < 200; i++) begin
        oe_tvalid = 1; oe_tdata = oe_stream[i].data; oe_tlast = 0; oe_m_tready = 1;
        @(negedge clk);
    end
    oe_reset();
    for (int op = 1; op <= 4; op++) begin
        oe_random_job(3'(op), 40, 2);
        oe_run(3'(op), 40, 2);
    end
endtask
