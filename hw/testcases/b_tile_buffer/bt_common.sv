// b_tile_buffer helpers. Requirements BF1-BF9: docs/hw/buffers.md.
//
// Reference model: the contents of both banks, the write bank, the read bank and the
// number of full banks, updated with the rules of the spec (commit only with a free
// bank, release only with a full bank, writes ignored without a free bank; the memory
// itself is not reset, so a write in the reset cycle lands). A read
// request taken at an edge is queued with the model word of the read bank at that
// edge; data handshakes pop and compare. Flags are compared after every edge.
// Inputs change on the falling edge; outputs are sampled 1 ns after it.

logic [127:0] bt_model [2][int];
int           bt_m_wptr, bt_m_rptr, bt_m_full;
buf_word_t    bt_expect [$];
int           bt_reads_out;
int           bt_reqs_taken;     // read requests taken since the last reset

task automatic bt_check_flags(input string when_text);
    if (bt_bank_ready !== (bt_m_full != 2) || bt_tile_valid !== (bt_m_full != 0))
        tb_error($sformatf("%s: wr_bank_ready=%b rd_tile_valid=%b, model has %0d full banks",
                           when_text, bt_bank_ready, bt_tile_valid, bt_m_full));
endtask

// One cycle.
task automatic bt_cycle(input bit wr, input int wr_addr, input logic [127:0] data,
                        input bit commit, input bit rd, input int rd_addr,
                        input bit release_, input bit ready, input bit reset_n = 1);
    bit        req_take, out_take, valid_q, do_commit, do_release;
    buf_word_t got, exp;
    string     when_text;
    @(negedge clk);
    bt_rst_n     = reset_n;
    bt_wr_en     = wr;
    bt_wr_addr   = wr_addr;
    bt_wr_data   = data;
    bt_commit    = commit;
    bt_req_valid = rd;
    bt_rd_addr   = rd_addr;
    bt_tag_in    = $urandom();
    bt_release   = release_;
    bt_rd_ready  = ready;
    #1;
    req_take = rd && bt_req_ready;
    out_take = bt_rd_valid && ready;
    valid_q  = bt_rd_valid;
    got.data = bt_rd_data;
    got.tag  = bt_rd_tag;

    @(posedge clk);
    if (!reset_n) begin
        // The memory has no reset: a write in the reset cycle still lands, in the write
        // bank of before the reset.
        if (wr && bt_m_full != 2) bt_model[bt_m_wptr][wr_addr] = data;
        bt_expect.delete();
        bt_m_wptr = 0; bt_m_rptr = 0; bt_m_full = 0;
    end
    else begin
        if (out_take) begin
            if (bt_expect.size() == 0) tb_error("read data with no request");
            else begin
                exp = bt_expect.pop_front();
                if (got.data !== exp.data || got.tag !== exp.tag)
                    tb_error($sformatf("read: got %h/%0d expected %h/%0d", got.data, got.tag,
                                       exp.data, exp.tag));
                bt_reads_out++;
            end
        end
        if (req_take) begin
            bt_reqs_taken++;
            exp.data = bt_model[bt_m_rptr].exists(rd_addr) ? bt_model[bt_m_rptr][rd_addr] : 'x;
            exp.tag  = bt_tag_in;
            bt_expect.push_back(exp);
        end
        if (wr && bt_m_full != 2) bt_model[bt_m_wptr][wr_addr] = data;
        do_commit  = commit   && bt_m_full != 2;
        do_release = release_ && bt_m_full != 0;
        if (do_commit)  bt_m_wptr ^= 1;
        if (do_release) bt_m_rptr ^= 1;
        bt_m_full += int'(do_commit) - int'(do_release);
    end
    #1;
    if (!reset_n && bt_rd_valid !== 1'b0) tb_error("reset: rd_valid not 0");
    when_text = reset_n ? "cycle" : "reset";       // xsim 2025.1 crashes on a string ternary
    bt_check_flags(when_text);                     // passed straight to a string argument
    if (reset_n && valid_q && !ready &&
        (bt_rd_valid !== 1'b1 || bt_rd_data !== got.data || bt_rd_tag !== got.tag))
        tb_error("back-pressure: read data changed");
endtask

task automatic bt_idle(input bit ready = 1);
    bt_cycle(0, 0, '0, 0, 0, 0, 0, ready);
endtask

task automatic bt_reset();
    bt_model[0].delete();
    bt_model[1].delete();
    bt_reads_out = 0;
    bt_reqs_taken = 0;
    bt_cycle(0, 0, '0, 0, 0, 0, 0, 1, 0);
endtask

// Write a whole tile of k beats into the write bank and commit it.
task automatic bt_write_tile(input int k);
    for (int a = 0; a < k; a++) bt_cycle(1, a, buf_random_beat(), a == k - 1, 0, 0, 0, 1);
endtask

// Read the k beats of the read bank in order (random rd_ready), then release it.
task automatic bt_read_tile(input int k, input int ready_pct = 100);
    int start = bt_reqs_taken, guard = 0;
    while (bt_reqs_taken - start < k) begin
        bt_cycle(0, 0, '0, 0, 1, bt_reqs_taken - start, 0, $urandom_range(1, 100) <= ready_pct);
        if (++guard > 100 * k + 100) begin tb_error("b_tile_buffer does not answer"); return; end
    end
    while (bt_expect.size() != 0) bt_idle($urandom_range(1, 100) <= ready_pct);
    bt_cycle(0, 0, '0, 0, 0, 0, 1, 1);
endtask
