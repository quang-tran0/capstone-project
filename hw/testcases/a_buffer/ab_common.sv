// a_buffer helpers. Requirements BF1-BF6: docs/draft, section "A Buffer and B Tile Buffer".
//
// Reference model: an associative array of the written beats. A read request taken at
// an edge (rd_req_valid and rd_req_ready) is queued with the model word of its address
// at that edge, before a write of the same edge (tests never read and write one
// address in the same cycle). Every data handshake (rd_valid and rd_ready) pops the
// queue and must match rd_data and rd_tag. The output holds while rd_ready = 0, and
// at most LATENCY requests are in flight.
// Inputs change on the falling edge; outputs are sampled 1 ns after it.

localparam int BUF_LATENCY = 3;

logic [127:0] ab_model [int];
typedef struct { logic [127:0] data; logic [BUF_TAG-1:0] tag; } buf_word_t;
buf_word_t ab_expect [$];
int        ab_reads_out;

function automatic logic [127:0] buf_random_beat();
    return {$urandom(), $urandom(), $urandom(), $urandom()};
endfunction

// One cycle. wr: write wr_addr <- data; rd: request rd_addr; ready: rd_ready.
task automatic ab_cycle(input bit wr, input int wr_addr, input logic [127:0] data,
                        input bit rd, input int rd_addr, input bit ready,
                        input bit reset_n = 1);
    bit        req_take, out_take, valid_q;
    buf_word_t got, exp;
    @(negedge clk);
    ab_rst_n     = reset_n;
    ab_wr_en     = wr;
    ab_wr_addr   = wr_addr;
    ab_wr_data   = data;
    ab_req_valid = rd;
    ab_rd_addr   = rd_addr;
    ab_tag_in    = $urandom();
    ab_rd_ready  = ready;
    #1;
    req_take = rd && ab_req_ready;
    out_take = ab_rd_valid && ready;
    valid_q  = ab_rd_valid;
    got.data = ab_rd_data;
    got.tag  = ab_rd_tag;
    if (rd && wr && rd_addr == wr_addr) tb_error("test reads and writes one address in a cycle");

    @(posedge clk);
    if (!reset_n) begin
        ab_expect.delete();
    end
    else begin
        if (out_take) begin
            if (ab_expect.size() == 0) tb_error("read data with no request");
            else begin
                exp = ab_expect.pop_front();
                if (got.data !== exp.data || got.tag !== exp.tag)
                    tb_error($sformatf("read: got %h/%0d expected %h/%0d", got.data, got.tag,
                                       exp.data, exp.tag));
                ab_reads_out++;
            end
        end
        if (req_take) begin
            exp.data = ab_model.exists(rd_addr) ? ab_model[rd_addr] : 'x;
            exp.tag  = ab_tag_in;
            ab_expect.push_back(exp);
        end
    end
    if (wr) ab_model[wr_addr] = data;      // the write lands at this edge
    #1;
    if (!reset_n && ab_rd_valid !== 1'b0) tb_error("reset: rd_valid not 0");
    if (reset_n && valid_q && !ready &&
        (ab_rd_valid !== 1'b1 || ab_rd_data !== got.data || ab_rd_tag !== got.tag))
        tb_error("back-pressure: read data changed");
    if (ab_expect.size() > BUF_LATENCY) tb_error("more requests in flight than the latency");
endtask

task automatic ab_reset();
    ab_model.delete();
    ab_reads_out = 0;
    ab_cycle(0, 0, '0, 0, 0, 1, 0);
endtask

// Wait until every request has been answered (rd_ready = 1, or random).
task automatic ab_flush(input int ready_pct = 100);
    int guard = 0;
    while (ab_expect.size() != 0) begin
        ab_cycle(0, 0, '0, 0, 0, $urandom_range(1, 100) <= ready_pct);
        if (++guard > 10000) begin tb_error("a_buffer does not answer"); return; end
    end
endtask
