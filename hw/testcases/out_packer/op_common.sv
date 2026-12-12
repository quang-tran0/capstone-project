// out_packer helpers. Requirements OP1-OP7: docs/draft, section "Output Packer".
//
// op_run starts a job of BATCH * NT * MT tiles, offers the 16 rows of every tile
// (random values, in_last on row 15, random overflow bits) with random in_valid, takes
// the stream with random m_tready and checks every beat (data, tlast), the done pulse,
// busy and the overflow pulses against a model built from the rows taken.
// Inputs change on the falling edge; outputs are sampled 1 ns after it.

typedef struct { logic [127:0] data; bit last; } op_beat_t;

int op_cycles_first, op_cycles_last;      // cycle of the first / last beat of the last run

task automatic op_reset();
    @(negedge clk);
    op_rst_n = 0; op_start = 0; op_in_valid = 0; op_tready = 0; op_in_last = 0;
    op_in_overflow = 0;
    @(posedge clk); #1;
    if (op_busy !== 1'b0 || op_tvalid !== 1'b0 || op_in_ready !== 1'b1 || op_done !== 1'b0 ||
        op_overflow !== 1'b0)
        tb_error("reset: busy, tvalid, done or overflow not 0, or in_ready not 1");
    @(negedge clk);
    op_rst_n = 1;
endtask

// valid_pct / ready_pct: probability of in_valid / m_tready per cycle.
// ovf_pct: probability that a row carries an overflow bit.
task automatic op_run(input int mt, nt, batch, input int valid_pct = 100,
                      input int ready_pct = 100, input int ovf_pct = 0);
    int rows = batch * nt * mt * 16;
    int sent = 0, got = 0, ovf_rows = 0, ovf_seen = 0, cycle = 0, dones = 0;
    bit take_q = 0, ovf_q = 0;
    op_beat_t exp [$];
    op_beat_t b;
    logic signed [31:0] row [16];
    logic [15:0] ovf;

    @(negedge clk);
    op_dim_mt = mt; op_dim_nt = nt; op_dim_batch = batch; op_start = 1;
    @(negedge clk);
    op_start = 0;
    if (op_busy !== 1'b1) tb_error("busy did not rise after start");
    op_cycles_first = -1;
    // first row
    foreach (row[j]) row[j] = $urandom();
    ovf = ($urandom_range(1, 100) <= ovf_pct) ? 16'(1 << $urandom_range(0, 15)) : '0;
    while (got < rows * 4) begin
        // inputs
        op_in_valid = (sent < rows) && ($urandom_range(1, 100) <= valid_pct);
        foreach (row[j]) op_in_data[j] = row[j];
        op_in_overflow = ovf;
        op_in_last = (sent % 16 == 15);
        op_tready = ($urandom_range(1, 100) <= ready_pct);
        #1;
        // overflow of the row taken in the previous cycle
        if (op_overflow !== ovf_q) tb_error($sformatf("overflow = %b, expected %b", op_overflow, ovf_q));
        // beat leaving
        if (op_tvalid && op_tready) begin
            if (op_cycles_first < 0) op_cycles_first = cycle;
            op_cycles_last = cycle;
            if (exp.size() == 0) tb_error("beat with no row behind it");
            else begin
                b = exp.pop_front();
                if (op_tdata !== b.data || op_tlast !== b.last)
                    tb_error($sformatf("beat %0d: data %h tlast %b, expected %h %b", got,
                                       op_tdata, op_tlast, b.data, b.last));
            end
            got++;
        end
        if (op_done !== (op_tvalid && op_tready && op_tlast)) tb_error("done not equal to the tlast handshake");
        if (op_done) dones++;
        if (op_tvalid === 1'b0 && op_tlast !== 1'b0) tb_error("tlast without tvalid");
        // row entering
        ovf_q = 0;
        if (op_in_valid && op_in_ready) begin
            for (int q = 0; q < 4; q++) begin
                for (int j = 0; j < 4; j++) b.data[32*j +: 32] = row[4*q + j];
                b.last = (sent == rows - 1) && q == 3;
                exp.push_back(b);
            end
            ovf_q = |ovf;
            sent++;
            foreach (row[j]) row[j] = $urandom();
            ovf = ($urandom_range(1, 100) <= ovf_pct) ? 16'(1 << $urandom_range(0, 15)) : '0;
        end
        @(negedge clk);
        cycle++;
        if (cycle > rows * 4 * 200 + 1000) begin tb_error("stream stuck"); break; end
    end
    op_in_valid = 0; op_tready = 0;
    #1;
    if (op_overflow !== ovf_q) tb_error("overflow of the last row");
    if (dones != 1) tb_error($sformatf("%0d done pulses, expected 1", dones));
    if (op_busy !== 1'b0) tb_error("busy still 1 after the last beat");
    if (op_tvalid !== 1'b0) tb_error("tvalid after the last beat");
endtask
