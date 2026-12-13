`timescale 1ns/1ps

// Ping-pong row buffer of the PL operators, with the statistics of each row.
//
// A row of `len` int32 values arrives as ceil(len/4) beats of 4 lanes (lane l of beat b is
// element 4b + l; lanes past the end of the row are padding). The buffer stores the row in
// one of two banks and, while it does, computes over the valid lanes only:
//   sum  of the values (signed, SUM_W bits)
//   max  and min of the values (signed 32 bits)
// When the last beat has been reduced, the bank is committed with these statistics and the
// next row goes to the other bank. The operator reads a committed bank as often as it needs
// (read latency 2) and releases it. Banks are committed and released in order; st_sel
// gives a look-ahead on the full flag and the statistics of either bank.
//
// Load pipeline: L1 accepts the beat (memory write) and masks the lanes, L2 reduces lane
// pairs, L3 accumulates, L4 commits. The first beat of a row is accepted only when its bank
// is free and no commit is in flight, so a row costs three idle input cycles at most.
//
// Spec: docs/hw/op_engine.md (Row Buffer, RB1-RB6).
module op_row_buffer #(
    parameter int LEN_MAX = 1536,
    parameter int SUM_W   = 44,
    localparam int LANES  = 4,
    localparam int BEATS  = (LEN_MAX + LANES - 1) / LANES,
    localparam int AW     = (BEATS > 1) ? $clog2(BEATS) : 1
) (
    input  logic                    clk,
    input  logic                    rst_n,
    input  logic [10:0]             len,        // 1..LEN_MAX, constant during a job

    // load side
    input  logic                    in_valid,
    output logic                    in_ready,
    input  logic [127:0]            in_data,

    // operator side
    output logic                    rd_avail,   // a committed row is waiting
    output logic signed [SUM_W-1:0] rd_sum,
    output logic signed [31:0]      rd_max,
    output logic signed [31:0]      rd_min,
    input  logic                    rd_en,
    input  logic [AW-1:0]           rd_addr,    // beat of the row
    output logic [127:0]            rd_data,    // two cycles after rd_en
    input  logic                    rd_release, // done with the row: free its bank

    // look-ahead: state and statistics of bank st_sel, so that the operator can prepare the
    // constants of the next row while it still reads the current one
    input  logic                    st_sel,
    output logic                    st_full,
    output logic signed [31:0]      st_max,
    output logic signed [31:0]      st_min
);
    // ---------------- row geometry ----------------
    logic [AW:0]  last_beat;        // ceil(len / 4) - 1
    logic [2:0]   last_lanes;       // valid lanes of the last beat, 1..4
    assign last_beat  = (AW+1)'((len + 11'd3) >> 2) - 1'b1;
    assign last_lanes = (len[1:0] == 2'd0) ? 3'd4 : {1'b0, len[1:0]};

    // ---------------- banks ----------------
    (* ram_style = "block" *) logic [127:0] mem [2 * (1 << AW)];
    logic [1:0] full;
    logic       wsel, rsel;
    logic signed [SUM_W-1:0] meta_sum [2];
    logic signed [31:0]      meta_max [2], meta_min [2];

    // ---------------- L1: accept ----------------
    logic [AW:0] beat;
    logic        busy_row;          // inside a row (beat > 0)
    logic        pend1, pend2, pend3;   // a last beat in L2 / L3 / L4 (commit in flight)
    logic        accept, is_last;

    assign in_ready = busy_row || (!full[wsel] && !pend1 && !pend2 && !pend3);
    assign accept   = in_valid && in_ready;
    assign is_last  = (beat == last_beat);

    logic                    v1, first1, last1;
    logic signed [31:0]      x1 [LANES];
    logic [LANES-1:0]        m1;

    always_ff @(posedge clk) begin
        if (accept) mem[{wsel, beat[AW-1:0]}] <= in_data;
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            beat     <= '0;
            busy_row <= 1'b0;
            v1       <= 1'b0;
        end
        else begin
            v1 <= accept;
            if (accept) begin
                beat     <= is_last ? '0 : beat + 1'b1;
                busy_row <= !is_last;
            end
        end
    end

    always_ff @(posedge clk) begin
        if (accept) begin
            first1 <= (beat == 0);
            last1  <= is_last;
            for (int l = 0; l < LANES; l++) begin
                x1[l] <= in_data[32*l +: 32];
                m1[l] <= !is_last || (l < last_lanes);
            end
        end
    end

    // ---------------- L2: lane pairs ----------------
    logic                    v2, first2, last2;
    logic signed [32:0]      s2 [2];
    logic signed [31:0]      mx2 [2], mn2 [2];
    localparam logic signed [31:0] NEG = 32'sh8000_0000, POS = 32'sh7FFF_FFFF;

    always_ff @(posedge clk) begin
        if (!rst_n) v2 <= 1'b0;
        else        v2 <= v1;
    end

    always_ff @(posedge clk) begin
        for (int p = 0; p < 2; p++) begin : pairs
            logic signed [31:0] a, b;
            logic               ma, mb;
            a  = x1[2*p];
            b  = x1[2*p+1];
            ma = m1[2*p];
            mb = m1[2*p+1];
            s2[p]  <= (ma ? 33'(a) : 33'sd0) + (mb ? 33'(b) : 33'sd0);
            mx2[p] <= (ma && (!mb || a >= b)) ? a : (mb ? b : NEG);
            mn2[p] <= (ma && (!mb || a <= b)) ? a : (mb ? b : POS);
        end
        first2 <= first1;
        last2  <= last1;
    end

    // ---------------- L3: accumulate ----------------
    logic signed [SUM_W-1:0] acc_sum, nxt_sum;
    logic signed [31:0]      acc_max, acc_min, nxt_max, nxt_min, bmax, bmin;
    logic                    v3, last3;

    always_comb begin
        bmax    = (mx2[0] >= mx2[1]) ? mx2[0] : mx2[1];
        bmin    = (mn2[0] <= mn2[1]) ? mn2[0] : mn2[1];
        nxt_sum = (first2 ? SUM_W'(0) : acc_sum) + SUM_W'(s2[0]) + SUM_W'(s2[1]);
        nxt_max = (first2 || bmax > acc_max) ? bmax : acc_max;
        nxt_min = (first2 || bmin < acc_min) ? bmin : acc_min;
    end

    always_ff @(posedge clk) begin
        if (!rst_n) v3 <= 1'b0;
        else        v3 <= v2;
        if (v2) {acc_sum, acc_max, acc_min} <= {nxt_sum, nxt_max, nxt_min};
        last3 <= last2;
    end

    // ---------------- L4: commit ----------------
    assign pend1 = v1 && last1;
    assign pend2 = v2 && last2;
    assign pend3 = v3 && last3;

    always_ff @(posedge clk) begin
        if (pend3) begin
            meta_sum[wsel] <= acc_sum;
            meta_max[wsel] <= acc_max;
            meta_min[wsel] <= acc_min;
        end
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            full <= '0;
            wsel <= 1'b0;
            rsel <= 1'b0;
        end
        else begin
            if (pend3) begin
                full[wsel] <= 1'b1;
                wsel       <= !wsel;
            end
            if (rd_release && full[rsel]) begin
                full[rsel] <= 1'b0;
                rsel       <= !rsel;
            end
        end
    end

    // ---------------- read ----------------
    logic [127:0] q1;
    always_ff @(posedge clk) begin
        if (rd_en) q1 <= mem[{rsel, rd_addr}];
        rd_data <= q1;
    end

    assign rd_avail = full[rsel];
    assign rd_sum   = meta_sum[rsel];
    assign rd_max   = meta_max[rsel];
    assign rd_min   = meta_min[rsel];
    assign st_full  = full[st_sel];
    assign st_max   = meta_max[st_sel];
    assign st_min   = meta_min[st_sel];
endmodule
