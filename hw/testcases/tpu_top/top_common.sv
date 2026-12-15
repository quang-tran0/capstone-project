// tpu_top helpers. Requirements: docs/hw/01 - Interface.md, 03 - Register Map.md and
// 04 - Programming Model.md (test T16).
//
// The jobs are built by gc_make_job (gemm_ctrl/gc_common.sv) or from real MiniLM tiles
// (top_tile_job). top_run programs the job through AXI4-Lite as the PS does (DIM_K,
// DIM_MT, DIM_NT, BATCH, CTRL.START), sends the input stream with random tvalid, takes
// the results with random m_tready and checks every beat and tlast; then it waits for
// irq, reads STATUS (DONE, OVERFLOW, PROTO_ERR as expected), clears DONE and checks
// CYCLES. Inputs change on the falling edge; outputs are sampled 1 ns after it.

int top_cycles;

task automatic top_reset();
    ax_target = 1;
    @(negedge clk);
    top_rst_n = 0; top_tvalid = 0; top_m_tready = 0;
    ax_awvalid = 0; ax_wvalid = 0; ax_arvalid = 0; ax_bready = 0; ax_rready = 0;
    repeat (2) @(negedge clk);                   // the datapath reset is registered
    #1;
    if (top_tready !== 1'b0 || top_m_tvalid !== 1'b0 || top_irq !== 1'b0 || top_bvalid !== 1'b0 ||
        top_rvalid !== 1'b0)
        tb_error("reset: s_axis_tready, m_axis_tvalid, irq, bvalid or rvalid not 0");
    @(negedge clk);
    top_rst_n = 1;
    ax_write(AX_CTRL, 4);                        // IRQ_EN
endtask

// A job of one tile from a real MiniLM tile (MT = NT = BATCH = 1): stream and the NumPy
// result in gc_stream / gc_expect.
task automatic top_tile_job(input gt_tile_t t);
    gc_beat_t b;
    gc_stream.delete(); gc_expect.delete(); gc_any_ovf = 0;
    gc_k = t.k; gc_mt = 1; gc_nt = 1; gc_batch = 1;
    b.ovf = '0;
    for (int h = 0; h < 4; h++) begin
        for (int w = 0; w < 4; w++) b.data[32*w +: 32] = {5'b0, t.s_row[4*h + w], t.m_row[4*h + w]};
        b.last = 0; gc_stream.push_back(b);
    end
    for (int k = 0; k < t.k; k++) begin
        for (int i = 0; i < 16; i++) b.data[8*i +: 8] = t.a[k][i];
        b.last = 0; gc_stream.push_back(b);
    end
    for (int h = 0; h < 2; h++) begin
        for (int c = 0; c < 8; c++) b.data[16*c +: 16] = {4'b0, t.n_col[8*h + c], t.m_col[8*h + c]};
        b.last = 0; gc_stream.push_back(b);
    end
    for (int h = 0; h < 4; h++) begin
        for (int c = 0; c < 4; c++) b.data[32*c +: 32] = t.bias[4*h + c];
        b.last = 0; gc_stream.push_back(b);
    end
    for (int k = 0; k < t.k; k++) begin
        for (int j = 0; j < 16; j++) b.data[8*j +: 8] = t.b[k][j];
        b.last = (k == t.k - 1); gc_stream.push_back(b);
    end
    for (int i = 0; i < 16; i++)
        for (int q = 0; q < 4; q++) begin
            for (int w = 0; w < 4; w++) begin
                b.data[32*w +: 32] = t.c[i][4*q + w];
                b.ovf[w] = t.ovf[i][4*q + w];
                gc_any_ovf |= t.ovf[i][4*q + w];
            end
            b.last = (i == 15 && q == 3);
            gc_expect.push_back(b);
        end
endtask

// Program and run the job in gc_stream / gc_expect.
task automatic top_run(input int valid_pct = 100, input int ready_pct = 100,
                       input bit expect_proto_err = 0);
    int idx = 0, got = 0, cycle = 0, limit;
    bit top_take = 1'b0;                         // the beat offered in the previous cycle was taken
    gc_beat_t e;
    logic [31:0] st, cyc;
    limit = 200 * (gc_stream.size() + gc_expect.size()) + 20000;
    ax_write(AX_DIM_K, gc_k); ax_write(AX_DIM_MT, gc_mt); ax_write(AX_DIM_NT, gc_nt);
    ax_write(AX_BATCH, gc_batch);
    ax_write(AX_CTRL, 32'h5);                    // START, IRQ_EN
    ax_expect(AX_STATUS, 1, "BUSY after START");
    @(negedge clk);
    while (got < gc_expect.size()) begin
        // AXI4-Stream: a beat offered and not taken stays offered (hw/sva AXIS1)
        top_tvalid = (idx < gc_stream.size()) &&
                     ((top_tvalid && !top_take) || $urandom_range(1, 100) <= valid_pct);
        top_tdata  = (idx < gc_stream.size()) ? gc_stream[idx].data : '0;
        top_tlast  = (idx < gc_stream.size()) ? gc_stream[idx].last : 1'b0;
        top_m_tready = ($urandom_range(1, 100) <= ready_pct);
        #1;
        top_take = top_tvalid && top_tready;
        if (top_take) idx++;
        if (top_m_tvalid && top_m_tready) begin
            e = gc_expect[got];
            for (int w = 0; w < 4; w++) if (e.ovf[w]) e.data[32*w +: 32] = top_m_tdata[32*w +: 32];
            if (top_m_tdata !== e.data || top_m_tlast !== e.last)
                tb_error($sformatf("beat %0d (tile %0d, row %0d, beat %0d): %h tlast %b, expected %h %b",
                                   got, got / 64, (got / 4) % 16, got % 4, top_m_tdata, top_m_tlast,
                                   e.data, e.last));
            got++;
        end
        @(negedge clk);
        cycle++;
        if (cycle > limit) begin
            tb_error($sformatf("job stuck: %0d of %0d beats in, %0d of %0d out", idx,
                               gc_stream.size(), got, gc_expect.size()));
            break;
        end
    end
    top_tvalid = 0; top_m_tready = 0;
    repeat (2) @(negedge clk);
    if (top_irq !== 1'b1) tb_error("irq not set after the last beat");
    if (top_m_tvalid !== 1'b0) tb_error("beat left after the last one");
    ax_read(AX_STATUS, st);
    if (st[1:0] !== 2'b10) tb_error($sformatf("STATUS 0x%0h: DONE = 1, BUSY = 0 expected", st));
    if (st[2] !== gc_any_ovf) tb_error($sformatf("STATUS.OVERFLOW = %b, expected %b", st[2], gc_any_ovf));
    if (st[3] !== expect_proto_err) tb_error($sformatf("STATUS.PROTO_ERR = %b, expected %b", st[3], expect_proto_err));
    ax_write(AX_STATUS, 32'hE);                  // clear DONE, OVERFLOW, PROTO_ERR
    #1;
    if (top_irq !== 1'b0) tb_error("irq still set after DONE was cleared");
    ax_read(AX_CYCLES, cyc);
    top_cycles = cyc;
    if (cyc == 0 || cyc > cycle + 20) tb_error($sformatf("CYCLES = %0d for a job of about %0d cycles", cyc, cycle));
endtask
