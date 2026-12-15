// gemm_ctrl helpers. Requirements GC1-GC8: docs/hw/gemm_ctrl.md.
//
// The controller runs in a harness of the real blocks around it (testbench: loader,
// A Buffer, B Tile Buffer, GEMM Tile, Output Packer). gc_make_job draws a random job
// (codes and fields per sub-job), builds its input stream in the order of the spec and
// the expected output stream: for every sub-job, column tile (outer) and row tile
// (inner), 16 rows of 4 beats, each element = Eq. 3.1 (rs_model). gc_run drives the
// stream with random tvalid, takes the output with random m_tready, and checks every
// beat, tlast, done, busy, and that nothing is left in any block at the end. An element
// whose expected result overflows is not compared (GEMM Tile GT2).
// Inputs change on the falling edge; outputs are sampled 1 ns after it.

typedef struct { logic [127:0] data; bit last; bit [3:0] ovf; } gc_beat_t;   // ovf: word not compared

gc_beat_t gc_stream [$], gc_expect [$];
int gc_k, gc_mt, gc_nt, gc_batch;
int gc_cycles;                               // cycles of the last gc_run, start to done
bit gc_any_ovf;                              // some expected element of the job overflows
int gc_cmd_cycles [$];                       // cycle of every tile command of the last gc_run

// realistic = 1: fields of real jobs (few overflows); 0: any field values.
task automatic gc_make_job(input int k, mt, nt, batch, input bit realistic = 1,
                           input bit tlast_row = 0);
    logic signed [7:0]  a [][];              // [row][k], 16*mt rows
    logic signed [7:0]  b [][];              // [k][col], 16*nt columns
    logic        [19:0] m_row [];
    logic signed [6:0]  s_row [];
    logic        [6:0]  m_col [];
    logic        [4:0]  n_col [];
    logic signed [31:0] bias [];
    gc_beat_t  bt;
    rs_result_t r;
    longint acc;
    int row, col;
    logic signed [7:0] av, bv;               // xsim 2025.1 widens a[i][k] of a 2-D dynamic
                                             // array to longint with wrong upper bits: copy first
    gc_stream.delete(); gc_expect.delete(); gc_any_ovf = 0;
    gc_k = k; gc_mt = mt; gc_nt = nt; gc_batch = batch;
    for (int sj = 0; sj < batch; sj++) begin
        a = new[16 * mt]; foreach (a[i]) a[i] = new[k];
        b = new[k];       foreach (b[i]) b[i] = new[16 * nt];
        m_row = new[16 * mt]; s_row = new[16 * mt];
        m_col = new[16 * nt]; n_col = new[16 * nt]; bias = new[16 * nt];
        foreach (a[i, kk]) a[i][kk] = 8'($urandom_range(0, 255));
        foreach (b[kk, j]) b[kk][j] = 8'($urandom_range(0, 255));
        for (int i = 0; i < 16 * mt; i++) begin
            m_row[i] = realistic ? $urandom_range(64, 127) : $urandom();
            s_row[i] = realistic ? $urandom_range(0, 8) - 9 : $urandom_range(0, 77) - 31;
        end
        for (int j = 0; j < 16 * nt; j++) begin
            m_col[j] = realistic ? $urandom_range(64, 127) : $urandom();
            n_col[j] = realistic ? $urandom_range(11, 18) : $urandom_range(0, 31);
            bias[j]  = realistic ? $signed($urandom()) >>> 12 : $signed($urandom());
        end
        // ROW packets
        for (int rt = 0; rt < mt; rt++) begin
            for (int h = 0; h < 4; h++) begin
                for (int w = 0; w < 4; w++)
                    bt.data[32*w +: 32] = {5'b0, s_row[16*rt + 4*h + w], m_row[16*rt + 4*h + w]};
                bt.last = 0; bt.ovf = '0;
                gc_stream.push_back(bt);
            end
            for (int kk = 0; kk < k; kk++) begin
                for (int i = 0; i < 16; i++) bt.data[8*i +: 8] = a[16*rt + i][kk];
                bt.last = tlast_row && rt == mt - 1 && kk == k - 1;
                gc_stream.push_back(bt);
            end
        end
        // COL packets
        for (int ct = 0; ct < nt; ct++) begin
            for (int h = 0; h < 2; h++) begin
                for (int c = 0; c < 8; c++)
                    bt.data[16*c +: 16] = {4'b0, n_col[16*ct + 8*h + c], m_col[16*ct + 8*h + c]};
                bt.last = 0;
                gc_stream.push_back(bt);
            end
            for (int h = 0; h < 4; h++) begin
                for (int c = 0; c < 4; c++) bt.data[32*c +: 32] = bias[16*ct + 4*h + c];
                bt.last = 0;
                gc_stream.push_back(bt);
            end
            for (int kk = 0; kk < k; kk++) begin
                for (int j = 0; j < 16; j++) bt.data[8*j +: 8] = b[kk][16*ct + j];
                bt.last = sj == batch - 1 && ct == nt - 1 && kk == k - 1;
                gc_stream.push_back(bt);
            end
        end
        // expected output: ct outer, rt inner, 16 rows of 4 beats
        for (int ct = 0; ct < nt; ct++)
            for (int rt = 0; rt < mt; rt++)
                for (int i = 0; i < 16; i++)
                    for (int q = 0; q < 4; q++) begin
                        for (int w = 0; w < 4; w++) begin
                            row = 16*rt + i;
                            col = 16*ct + 4*q + w;
                            acc = 0;
                            for (int kk = 0; kk < k; kk++) begin
                                av = a[row][kk];
                                bv = b[kk][col];
                                acc += longint'(av) * longint'(bv);
                            end
                            r = rs_model(rs_elem(acc, m_row[row], s_row[row], m_col[col],
                                                 n_col[col], bias[col]));
                            bt.data[32*w +: 32] = r.c;
                            bt.ovf[w] = r.overflow;
                            gc_any_ovf |= r.overflow;
                        end
                        bt.last = sj == batch - 1 && ct == nt - 1 && rt == mt - 1 && i == 15 && q == 3;
                        gc_expect.push_back(bt);
                    end
    end
endtask

task automatic gc_reset();
    @(negedge clk);
    gc_rst_n = 0; gc_start = 0; gc_tvalid = 0; gc_tready_out = 0;
    @(posedge clk); #1;
    if (gc_busy !== 1'b0 || gc_done !== 1'b0 || gc_cmd_valid !== 1'b0 || gc_req_valid !== 1'b0 ||
        gc_a_release !== 1'b0 || gc_b_release !== 1'b0)
        tb_error("reset: busy, done, cmd_valid, rd_req_valid or a release not 0");
    @(negedge clk);
    gc_rst_n = 1;
endtask

// valid_pct / ready_pct: probability of s_tvalid / m_tready per cycle.
task automatic gc_run(input int valid_pct = 100, input int ready_pct = 100);
    int idx = 0, got = 0, cycle = 0, dones = 0, limit;
    bit gc_take = 1'b0;           // the beat offered in the previous cycle was taken
    bit gc_trace = $test$plusargs("GC_TRACE");
    gc_beat_t e;
    limit = 200 * (gc_stream.size() + gc_expect.size()) + 20000;
    @(negedge clk);
    gc_dim_k = gc_k; gc_dim_mt = gc_mt; gc_dim_nt = gc_nt; gc_dim_batch = gc_batch;
    gc_start = 1;
    @(negedge clk);
    gc_start = 0;
    if (gc_busy !== 1'b1) tb_error("busy did not rise after start");
    gc_cmd_cycles.delete();
    while (got < gc_expect.size()) begin
        // AXI4-Stream: a beat offered and not taken stays offered (hw/sva AXIS1)
        gc_tvalid = (idx < gc_stream.size()) &&
                    ((gc_tvalid && !gc_take) || $urandom_range(1, 100) <= valid_pct);
        gc_tdata  = (idx < gc_stream.size()) ? gc_stream[idx].data : '0;
        gc_tlast  = (idx < gc_stream.size()) ? gc_stream[idx].last : 1'b0;
        gc_tready_out = ($urandom_range(1, 100) <= ready_pct);
        #1;
        gc_take = gc_tvalid && gc_tready;
        if (gc_take) idx++;
        if (gc_cmd_valid && gc_cmd_ready) gc_cmd_cycles.push_back(cycle);
        if (gc_trace) begin
            if (gc_cmd_valid && gc_cmd_ready) $display("gc %0d: tile command", cycle);
            if (gc_b_release) $display("gc %0d: B release", cycle);
            if (gc_a_release) $display("gc %0d: A release", cycle);
            if (gc_b_commit && gc_b_wr_en) $display("gc %0d: B commit", cycle);
            if (gc_out_valid && gc_out_ready && gc_out_row == 0) $display("gc %0d: first row out", cycle);
            if (gc_m_tvalid && gc_tready_out && gc_m_tlast) $display("gc %0d: tlast", cycle);
        end
        if (gc_a_rd_valid !== gc_b_rd_valid || (gc_a_rd_valid && gc_a_rd_tag !== gc_b_rd_tag))
            tb_error("A and B read pipelines out of step");
        if (gc_m_tvalid && gc_tready_out) begin
            e = gc_expect[got];
            for (int w = 0; w < 4; w++) if (e.ovf[w]) e.data[32*w +: 32] = gc_m_tdata[32*w +: 32];
            if (gc_m_tdata !== e.data || gc_m_tlast !== e.last)
                tb_error($sformatf("beat %0d (tile %0d, row %0d, beat %0d): %h tlast %b, expected %h %b",
                                   got, got / 64, (got / 4) % 16, got % 4, gc_m_tdata, gc_m_tlast,
                                   e.data, e.last));
            got++;
        end
        if (gc_done) begin
            dones++;
            if (!(gc_m_tvalid && gc_tready_out && gc_m_tlast)) tb_error("done without the last beat");
        end
        @(negedge clk);
        cycle++;
        if (cycle > limit) begin
            tb_error($sformatf("job stuck: %0d of %0d beats in, %0d of %0d out", idx,
                               gc_stream.size(), got, gc_expect.size()));
            break;
        end
    end
    gc_cycles = cycle;
    gc_tvalid = 0; gc_tready_out = 0;
    #1;
    if (dones != 1) tb_error($sformatf("%0d done pulses, expected 1", dones));
    if (idx != gc_stream.size()) tb_error($sformatf("%0d of %0d input beats taken", idx, gc_stream.size()));
    if (gc_busy || gc_ld_busy || gc_op_busy || gc_tile_busy || gc_tile_valid || gc_a_ready)
        tb_error("a block is still busy, or a B tile or A is still held, after done");
    if (gc_proto_err) tb_error("proto_err set by a correct stream");
endtask
