// sync_fifo helpers. An independent queue model checks ordering, flags, level,
// pointer wraparound and rejected requests every cycle.
// Inputs change on the falling edge; outputs are checked 1 ns after the rising edge.

logic [FIFO_DATA_WIDTH-1:0] fifo_ref_queue [$];

task automatic fifo_check_state();
    if (int'(fifo_level) != fifo_ref_queue.size() ||
        fifo_empty !== (fifo_ref_queue.size() == 0) ||
        fifo_full  !== (fifo_ref_queue.size() == FIFO_DEPTH))
        tb_error($sformatf("flags/level: level=%0d expected=%0d full=%b empty=%b",
                           fifo_level, fifo_ref_queue.size(), fifo_full, fifo_empty));
    if (fifo_ref_queue.size() != 0 && fifo_rd_data !== fifo_ref_queue[0])
        tb_error($sformatf("head: got %h expected %h", fifo_rd_data, fifo_ref_queue[0]));
endtask

// One clock cycle. reset_n = 0 asserts reset for this cycle.
task automatic fifo_cycle(input bit write_req, read_req,
                          input logic [FIFO_DATA_WIDTH-1:0] data,
                          input bit reset_n = 1);
    logic [FIFO_DATA_WIDTH-1:0] removed;
    @(negedge clk);
    fifo_rst_n   = reset_n;
    fifo_wr_en   = write_req;
    fifo_rd_en   = read_req;
    fifo_wr_data = data;
    // The old head is consumed before this edge's write is appended.
    @(posedge clk);
    if (!reset_n) begin
        fifo_ref_queue.delete();
    end else begin
        fifo_check_state();
        if (read_req && fifo_ref_queue.size() != 0)
            removed = fifo_ref_queue.pop_front();
        if (write_req && fifo_ref_queue.size() < FIFO_DEPTH)
            fifo_ref_queue.push_back(data);
    end
    #1;
    fifo_check_state();
endtask

// Every FIFO test starts from reset.
task automatic fifo_reset();
    fifo_cycle(0, 0, '0, 0);
endtask

// Random word covering every data bit, including the high lanes of wide words.
function automatic logic [FIFO_DATA_WIDTH-1:0] fifo_random_word();
    logic [FIFO_DATA_WIDTH-1:0] data;
    for (int b = 0; b < FIFO_DATA_WIDTH; b++) data[b] = $urandom_range(0, 1);
    return data;
endfunction
