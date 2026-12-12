// gemm_loader helpers. Requirements LD1-LD8: docs/draft, section "GEMM Loader".
//
// ld_make_job builds the input stream of a job (header and operand beats in the order
// of the spec) and, from it, the expected writes into the A Buffer (address, data), the
// expected writes into the B Tile Buffer (address, data, commit) and the expected row
// scale table of each sub-job. ld_run drives the stream with random tvalid, random
// b_bank_ready and a random delay before a_release, and checks every write when it
// happens, the row table when a_ready rises, and proto_err at the end.
// Inputs change on the falling edge; outputs are sampled 1 ns after it.

typedef struct { logic [127:0] data; bit last; } ld_beat_t;
typedef struct { int addr; logic [127:0] data; bit commit; } ld_write_t;

ld_beat_t  ld_stream [$];
ld_write_t ld_exp_a [$], ld_exp_b [$];
logic [19:0]       ld_exp_m [$][16];      // per sub-job and row tile, in order
logic signed [6:0] ld_exp_s [$][16];
int ld_k, ld_mt, ld_nt, ld_batch;

function automatic logic [127:0] ld_random_beat();
    return {$urandom(), $urandom(), $urandom(), $urandom()};
endfunction

// tlast_row: also set tlast at the end of every ROW section (weight-job style).
task automatic ld_make_job(input int k, mt, nt, batch, input bit tlast_row = 0);
    ld_beat_t  b;
    ld_write_t w;
    logic [19:0]       m [16];
    logic signed [6:0] sr [16];
    ld_stream.delete(); ld_exp_a.delete(); ld_exp_b.delete();
    ld_exp_m.delete(); ld_exp_s.delete();
    ld_k = k; ld_mt = mt; ld_nt = nt; ld_batch = batch;
    for (int bt = 0; bt < batch; bt++) begin
        for (int rt = 0; rt < mt; rt++) begin
            for (int i = 0; i < 16; i++) begin
                m[i]  = $urandom();
                sr[i] = $urandom();
            end
            ld_exp_m.push_back(m);
            ld_exp_s.push_back(sr);
            for (int h = 0; h < 4; h++) begin
                for (int i = 0; i < 4; i++)
                    b.data[32*i +: 32] = {5'($urandom()), sr[4*h+i], m[4*h+i]};
                b.last = 0;
                ld_stream.push_back(b);
            end
            for (int kk = 0; kk < k; kk++) begin
                b.data = ld_random_beat();
                b.last = tlast_row && rt == mt - 1 && kk == k - 1;
                ld_stream.push_back(b);
                w.addr = rt * LD_K_MAX + kk; w.data = b.data; w.commit = 0;
                ld_exp_a.push_back(w);
            end
        end
        for (int ct = 0; ct < nt; ct++) begin
            for (int h = 0; h < 6; h++) begin
                b.data = ld_random_beat(); b.last = 0;
                ld_stream.push_back(b);
                w.addr = LD_K_MAX + h; w.data = b.data; w.commit = 0;
                ld_exp_b.push_back(w);
            end
            for (int kk = 0; kk < k; kk++) begin
                b.data = ld_random_beat();
                b.last = bt == batch - 1 && ct == nt - 1 && kk == k - 1;
                ld_stream.push_back(b);
                w.addr = kk; w.data = b.data; w.commit = (kk == k - 1);
                ld_exp_b.push_back(w);
            end
        end
    end
endtask

task automatic ld_reset();
    @(negedge clk);
    ld_rst_n = 0; ld_start = 0; ld_tvalid = 0; ld_a_release = 0; ld_bank_ready = 1;
    @(posedge clk); #1;
    if (ld_busy !== 1'b0 || ld_tready !== 1'b0 || ld_a_ready !== 1'b0 || ld_proto_err !== 1'b0)
        tb_error("reset: busy, tready, a_ready or proto_err not 0");
    @(negedge clk);
    ld_rst_n = 1;
endtask

// Check the row table of the sub-job whose ROW section has just been loaded.
task automatic ld_check_rows(input int bt);
    for (int rt = 0; rt < ld_mt; rt++) begin
        ld_row_sel = rt;
        #0.1;
        for (int i = 0; i < 16; i++)
            if (ld_row_m_row[i] !== ld_exp_m[bt * ld_mt + rt][i] ||
                ld_row_s_row[i] !== ld_exp_s[bt * ld_mt + rt][i])
                tb_error($sformatf("row table, sub-job %0d tile %0d row %0d: %0d/%0d expected %0d/%0d",
                                   bt, rt, i, ld_row_m_row[i], ld_row_s_row[i],
                                   ld_exp_m[bt * ld_mt + rt][i], ld_exp_s[bt * ld_mt + rt][i]));
    end
endtask

// Run the job built by ld_make_job. stream: replace the stream (proto tests may edit it).
task automatic ld_run(input int valid_pct = 100, input int bank_pct = 100,
                      input int release_delay = 0, input bit expect_proto_err = 0);
    int idx = 0, cycle = 0, release_in = -1, bt_loaded = 0;
    bit a_take, b_take, take, commit_q, a_ready_q;
    ld_write_t exp;
    @(negedge clk);
    ld_dim_k = ld_k; ld_dim_mt = ld_mt; ld_dim_nt = ld_nt; ld_dim_batch = ld_batch;
    ld_start = 1;
    @(posedge clk); #1;
    @(negedge clk);
    ld_start = 0;
    while (ld_busy || idx < ld_stream.size()) begin
        // inputs for this cycle
        // AXI4-Stream: a beat offered and not taken stays offered (hw/sva AXIS1)
        ld_tvalid     = (idx < ld_stream.size()) &&
                        ((ld_tvalid && !take) || $urandom_range(1, 100) <= valid_pct);
        ld_tdata      = (idx < ld_stream.size()) ? ld_stream[idx].data : ld_random_beat();
        ld_tlast      = (idx < ld_stream.size()) ? ld_stream[idx].last : 1'b0;
        ld_bank_ready = ($urandom_range(1, 100) <= bank_pct);
        ld_a_release  = (release_in == 0);
        #1;
        // the row table of a freshly loaded sub-job
        if (ld_a_ready && !a_ready_q) begin
            ld_check_rows(bt_loaded);
            bt_loaded++;
            release_in = release_delay + 1;   // a_release of this cycle is already applied
        end
        a_ready_q = ld_a_ready;
        take = ld_tvalid && ld_tready;
        if (ld_b_wr_en && !ld_bank_ready) tb_error("B write without a free bank");
        if (ld_a_wr_en) begin
            if (ld_exp_a.size() == 0) tb_error("unexpected A write");
            else begin
                exp = ld_exp_a.pop_front();
                if (ld_a_wr_addr !== exp.addr || ld_a_wr_data !== exp.data)
                    tb_error($sformatf("A write: addr %0d expected %0d", ld_a_wr_addr, exp.addr));
            end
        end
        if (ld_b_wr_en) begin
            if (ld_exp_b.size() == 0) tb_error("unexpected B write");
            else begin
                exp = ld_exp_b.pop_front();
                if (ld_b_wr_addr !== exp.addr || ld_b_wr_data !== exp.data || ld_b_commit !== exp.commit)
                    tb_error($sformatf("B write: addr %0d commit %b, expected %0d %b", ld_b_wr_addr,
                                       ld_b_commit, exp.addr, exp.commit));
            end
        end
        else if (ld_b_commit) tb_error("commit without a write");
        if (ld_a_wr_en && !take) tb_error("A write without a taken beat");
        if (ld_a_wr_en && a_ready_q && ld_a_ready && !ld_a_release)
            tb_error("A of the next sub-job written before a_release");
        @(posedge clk);
        if (take) idx++;
        if (release_in >= 0) release_in--;
        if (release_in < -1) release_in = -1;
        if (++cycle > 100 * (ld_stream.size() + 100) + 100 * release_delay * ld_batch) begin
            tb_error($sformatf("loader does not finish: %0d of %0d beats", idx, ld_stream.size()));
            return;
        end
        @(negedge clk);
    end
    ld_tvalid = 0;
    if (ld_exp_a.size() != 0 || ld_exp_b.size() != 0)
        tb_error($sformatf("%0d A and %0d B writes missing", ld_exp_a.size(), ld_exp_b.size()));
    if (ld_proto_err !== expect_proto_err)
        tb_error($sformatf("proto_err=%b expected %b", ld_proto_err, expect_proto_err));
    // release the A of the last sub-job for the next job
    if (ld_a_ready) begin
        ld_a_release = 1;
        @(posedge clk); #1;
        @(negedge clk);
        ld_a_release = 0;
    end
endtask
