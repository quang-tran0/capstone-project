`timescale 1ns/1ps

// Integer LayerNorm of a row of L int32 values (layers/int_layer_norm.py
// IntLayerNorm.normalize, bit-exact), output in Q.16:
//
//   d_i   = L * x_i - sum(x)                         exact centring, no division
//   sh    = max(0, bitlen(max |d|) - 17)             max |d| = max(L*max - sum, sum - L*min)
//   e_i   = d_i >>> sh                               18 bits
//   Q     = sum e_i**2;  1/sqrt(Q) = y * 2**-n       rsqrt_unit (of 1 when Q = 0: then every
//                                                    e_i = 0, so norm = 0 and out = B)
//   norm  = clip(rshift(e_i * y, n - 17), +-(2**17 - 1))      Q.17, d / ||d||
//   out_i = rshift(norm * G_i, 11) + B_i             G = gamma * sqrt(L) in Q.10, B = beta Q.16
//   rshift(v, s) = (v + 2**(s-1)) >>> s for s > 0, v << -s otherwise
//
// G (18 bits, the low bits of each int32 lane) and B (int32) are written before the rows
// through the parameter port, one beat of four lanes per address. Per row the unit
//   CONST  derives sh from the statistics of the row buffer (4 cycles),
//   PASS A reads the row and accumulates Q,
//   WAIT   runs the rsqrt (9 cycles),
//   PASS B reads the row again and computes the outputs (credit to the output FIFO).
// The next row starts when the pipeline is empty. Outputs are 4 int32 per beat, padding
// lanes 0. overflow: an output does not fit 32 bits (one-cycle pulse; data not specified).
//
// Spec: docs/hw/op_engine.md (LayerNorm Unit, LN1-LN7).
module layernorm_unit #(
    parameter int LEN_MAX    = 384,
    parameter int FIFO_DEPTH = 32,
    localparam int BEATS     = (LEN_MAX + 3) / 4,
    localparam int AW        = (BEATS > 1) ? $clog2(BEATS) : 1
) (
    input  logic          clk,
    input  logic          rst_n,
    input  logic [10:0]   len,          // 1..LEN_MAX, constant during a job

    // parameters: sel 0 = G (gamma * sqrt(L), Q.10), 1 = B (beta, Q.16)
    input  logic          par_wr_en,
    input  logic          par_wr_sel,
    input  logic [AW-1:0] par_wr_addr,
    input  logic [127:0]  par_wr_data,

    input  logic          in_valid,
    output logic          in_ready,
    input  logic [127:0]  in_data,

    output logic          out_valid,
    input  logic          out_ready,
    output logic [127:0]  out_data,
    output logic          overflow
);
    localparam int CW    = $clog2(FIFO_DEPTH + 1);
    localparam int SUM_W = 32 + $clog2(LEN_MAX + 1);
    localparam int PW    = 44;                  // L * x: 12 x 32 bits
    localparam int DW    = 46;                  // L * x - sum

    // ---------------- parameters ----------------
    logic [71:0]  gamma_mem [1 << AW];
    logic [127:0] beta_mem  [1 << AW];
    always_ff @(posedge clk) begin
        if (par_wr_en && !par_wr_sel)
            gamma_mem[par_wr_addr] <= {par_wr_data[96 +: 18], par_wr_data[64 +: 18],
                                       par_wr_data[32 +: 18], par_wr_data[0 +: 18]};
        if (par_wr_en && par_wr_sel)
            beta_mem[par_wr_addr] <= par_wr_data;
    end

    // ---------------- row buffer ----------------
    logic                    rd_avail, rd_en, rd_release;
    logic [AW-1:0]           rd_addr;
    logic [127:0]            rd_data;
    logic signed [SUM_W-1:0] rd_sum;
    logic signed [31:0]      rd_max, rd_min;

    op_row_buffer #(.LEN_MAX(LEN_MAX), .SUM_W(SUM_W)) u_buf (
        .clk, .rst_n, .len,
        .in_valid, .in_ready, .in_data,
        .rd_avail, .rd_sum, .rd_max, .rd_min,
        .rd_en, .rd_addr, .rd_data, .rd_release,
        .st_sel(1'b0), .st_full(), .st_max(), .st_min()
    );

    // ---------------- geometry ----------------
    logic [AW:0] last_beat;
    logic [2:0]  last_lanes;
    assign last_beat  = (AW+1)'((len + 11'd3) >> 2) - 1'b1;
    assign last_lanes = (len[1:0] == 2'd0) ? 3'd4 : {1'b0, len[1:0]};

    // ---------------- control ----------------
    typedef enum logic [2:0] {S_IDLE, S_CONST, S_PASSA, S_WAITA, S_RSQRT, S_PASSB} state_t;
    localparam int PL = 15;
    state_t        state;
    logic [1:0]    step;
    logic [AW:0]   beat;
    logic          issue, pass_b, a_done, rs_valid;
    logic [CW-1:0] cused;
    logic          out_pop;
    logic [PL:0]   tv;

    assign pass_b     = (state == S_PASSB);
    assign issue      = (state == S_PASSA) || (pass_b && cused < CW'(FIFO_DEPTH));
    assign rd_en      = issue;
    assign rd_addr    = beat[AW-1:0];
    assign rd_release = pass_b && issue && (beat == last_beat);

    // row constants
    logic signed [PW-1:0]    lmax, lmin;
    logic signed [DW-1:0]    dmax, ndmin;
    logic signed [11:0]      len_s;             // local copy next to the DSPs (len is static)
    always_ff @(posedge clk) len_s <= $signed({1'b0, len});
    logic        [DW-1:0]    peak;
    logic signed [SUM_W-1:0] sum;
    logic        [5:0]       sh;
    logic        [47:0]      sumsq;
    logic        [16:0]      y, rs_m;
    logic        [5:0]       rs_n;
    logic        [4:0]       k;                 // n - 16, 0..23

    always_ff @(posedge clk) begin
        if (state == S_CONST) case (step)
            2'd0: begin
                lmax <= len_s * rd_max;
                lmin <= len_s * rd_min;
                sum  <= rd_sum;
            end
            2'd1: begin
                dmax  <= DW'(lmax) - DW'(sum);
                ndmin <= DW'(sum) - DW'(lmin);
            end
            2'd2: peak <= (dmax >= ndmin) ? dmax : ndmin;
            2'd3: begin
                sh <= '0;
                for (int b = 18; b <= DW; b++) if (peak[b-1]) sh <= 6'(b - 17);
            end
        endcase
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state <= S_IDLE;
            step  <= '0;
            beat  <= '0;
        end
        else case (state)
            S_IDLE: if (rd_avail && tv == '0) begin
                state <= S_CONST;
                step  <= '0;
            end
            S_CONST: begin
                step <= step + 1'b1;
                if (step == 2'd3) begin
                    state <= S_PASSA;
                    beat  <= '0;
                end
            end
            S_PASSA: begin
                beat <= beat + 1'b1;
                if (beat == last_beat) state <= S_WAITA;
            end
            S_WAITA: if (a_done) state <= S_RSQRT;
            S_RSQRT: if (rs_valid) begin
                state <= S_PASSB;
                beat  <= '0;
            end
            S_PASSB: if (issue) begin
                beat <= beat + 1'b1;
                if (beat == last_beat) state <= S_IDLE;
            end
            default: state <= S_IDLE;
        endcase
    end

    // ---------------- pipeline tags ----------------
    // during cycle issue + j the tag of that beat sits in index j - 1
    logic [AW-1:0] tb [PL+1];
    logic          tl [PL+1], tf [PL+1], tp [PL+1];

    always_ff @(posedge clk) begin
        if (!rst_n) tv <= '0;
        else        tv <= {tv[PL-1:0], issue};
    end
    always_ff @(posedge clk) begin
        tb[0] <= beat[AW-1:0];
        tl[0] <= (beat == last_beat);
        tf[0] <= (beat == 0);
        tp[0] <= pass_b;
        for (int i = 1; i <= PL; i++) begin
            tb[i] <= tb[i-1];
            tl[i] <= tl[i-1];
            tf[i] <= tf[i-1];
            tp[i] <= tp[i-1];
        end
    end

    // ---------------- parameter reads ----------------
    logic [71:0]  g11;
    logic [127:0] b14;
    always_ff @(posedge clk) begin
        g11 <= gamma_mem[tb[9]];        // used during issue + 11
        b14 <= beta_mem[tb[12]];        // used during issue + 14
    end

    // ---------------- lanes ----------------
    logic [35:0]        sq8 [4];
    logic signed [31:0] o15 [4];
    logic [3:0]         ovf15;
    logic [3:0]         m15;

    for (genvar l = 0; l < 4; l++) begin : lane
        (* use_dsp = "yes" *) logic signed [PW-1:0] lx3, lx4;
        logic signed [DW-1:0] d5;
        logic signed [17:0]   e6;
        (* use_dsp = "yes" *) logic signed [36:0] p7, p8;
        logic signed [38:0]   r9;
        logic signed [38:0]   c10;
        logic signed [17:0]   n11;
        (* use_dsp = "yes" *) logic signed [35:0] q12, q13;
        logic signed [25:0]   s14;
        logic                 k3, k4, k5, k6, k7, k8, k9, k10, k11, k12, k13, k14;
        logic signed [32:0]   o;

        always_ff @(posedge clk) begin
            // 3, 4: L * x (rd_data valid, tags in [1])
            lx3 <= len_s * $signed(rd_data[32*l +: 32]);
            lx4 <= lx3;
            k3  <= !tl[1] || (l < last_lanes);
            k4  <= k3;
            // 5: d
            d5 <= DW'(lx4) - DW'(sum);
            k5 <= k4;
            // 6: e = d >>> sh
            e6 <= 18'(d5 >>> sh);
            k6 <= k5;
            // 7, 8: pass A: e * e;  pass B: e * y
            p7 <= tp[5] ? 37'(e6) * 37'($signed({1'b0, y})) : 37'(e6) * 37'(e6);
            p8 <= p7;
            {k7, k8} <= {k6, k7};
            // 9, 10: rshift(2p, k)
            r9  <= (39'(p8) <<< 1) + ((k == 0) ? 39'sd0 : (39'sd1 <<< (k - 5'd1)));
            c10 <= r9 >>> k;
            {k9, k10} <= {k8, k9};
            // 11: clip
            n11 <= (c10 >  39'sd131071) ? 18'sd131071 :
                   (c10 < -39'sd131071) ? -18'sd131071 : 18'(c10);
            k11 <= k10;
            // 12, 13: norm * G
            q12 <= n11 * $signed(g11[18*l +: 18]);
            q13 <= q12;
            {k12, k13} <= {k11, k12};
            // 14: rshift 11
            s14 <= 26'((q13 + 36'sd1024) >>> 11);
            k14 <= k13;
            // 15: + B
            o15[l]   <= k14 ? 32'(o) : 32'sd0;
            ovf15[l] <= k14 && (o > 33'sd2147483647 || o < -33'sd2147483648);
        end
        assign o = 33'(s14) + 33'($signed(b14[32*l +: 32]));
        assign sq8[l] = k8 ? 36'(p8) : 36'd0;
    end

    // ---------------- pass A: sum of squares ----------------
    logic [37:0] ps9 [2];
    logic [37:0] bs10;
    always_ff @(posedge clk) begin
        ps9[0] <= 38'(sq8[0]) + 38'(sq8[1]);
        ps9[1] <= 38'(sq8[2]) + 38'(sq8[3]);
        bs10   <= ps9[0] + ps9[1];
    end

    always_ff @(posedge clk) begin
        if (!rst_n) a_done <= 1'b0;
        else        a_done <= tv[9] && !tp[9] && tl[9];
        if (tv[9] && !tp[9]) sumsq <= (tf[9] ? 48'd0 : sumsq) + 48'(bs10);
    end

    rsqrt_unit #(.VW(48)) u_rsqrt (
        .clk, .rst_n,
        .in_valid(a_done), .in_value((sumsq == 0) ? 48'd1 : sumsq),
        .out_valid(rs_valid), .out_m(rs_m), .out_n(rs_n)
    );

    always_ff @(posedge clk) begin
        if (rs_valid) begin
            y <= rs_m;
            k <= 5'(rs_n - 6'd16);
        end
    end

    // ---------------- output ----------------
    logic         out_wr, empty;
    logic [127:0] out_beat;
    assign out_wr   = tv[14] && tp[14];
    assign out_beat = {o15[3], o15[2], o15[1], o15[0]};

    always_ff @(posedge clk) begin
        if (!rst_n) overflow <= 1'b0;
        else        overflow <= out_wr && (ovf15 != 0);
    end

    always_ff @(posedge clk) begin
        if (!rst_n) cused <= '0;
        else        cused <= cused + CW'(pass_b && issue) - CW'(out_pop);
    end

    sync_fifo #(.DATA_WIDTH(128), .DEPTH(FIFO_DEPTH)) u_out (
        .clk, .rst_n,
        .wr_en(out_wr), .wr_data(out_beat),
        .rd_en(out_pop), .rd_data(out_data),
        .full(), .empty, .level()
    );
    assign out_valid = !empty;
    assign out_pop   = out_valid && out_ready;
endmodule
