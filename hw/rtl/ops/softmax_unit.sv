`timescale 1ns/1ps

// Softmax of a row of Q.16 scores as INT8 codes, the row total and the reciprocal that the
// context job needs (utils/softmax.py softmax_fixed and utils/reciprocal.py
// reciprocal_fixed(127 E, Q.15), bit-exact; all keys valid):
//
//   t    = min(peak - x, 2**20)                 t >= 2**20 gives e = 0 either way
//   w    = rshift(t * 47274, 15)                47274 = log2(e) in Q.15;  w in Q.16
//   e    = 2**-w = X[rshift(w mod 2**16, 8)] >> (w >> 16), 0 if w >> 16 >= 16   (Q.15)
//   code = rshift(127 * e, 15)                  in [0, 127]
//   E    = sum of e;   1/(127 E) = m * 2**-n    (recip_unit)
//
// Rows come in through an op_row_buffer (max gives the peak). The row is read once, one
// beat per cycle, through the exponent pipeline:
//   read (2) - t - t * 47274 (2, DSP) - rounding - index - ROM - shift - code, sum - pack
// The output of a row is ceil(len/16) code beats (code j in byte j % 16 of beat j / 16,
// padding bytes 0), then one trailer beat: lane 0 = E, lane 1 = m, lane 2 = n.
// The trailer leaves the reciprocal pipeline after the codes of the next row may have
// started, so trailers have their own FIFO and the output takes them in row order.
//
// Spec: docs/hw/op_engine.md (Softmax Unit, SM1-SM6).
module softmax_unit #(
    parameter int LEN_MAX    = 1536,
    parameter int FIFO_DEPTH = 32,
    localparam int BEATS     = (LEN_MAX + 3) / 4,
    localparam int AW        = (BEATS > 1) ? $clog2(BEATS) : 1,
    localparam int EW        = $clog2(LEN_MAX * 32768 + 1)     // width of E
) (
    input  logic         clk,
    input  logic         rst_n,
    input  logic [10:0]  len,           // 1..LEN_MAX, constant during a job

    input  logic         in_valid,
    output logic         in_ready,
    input  logic [127:0] in_data,

    output logic         out_valid,
    input  logic         out_ready,
    output logic [127:0] out_data
);
    import ops_lut_pkg::*;

    localparam int CW    = $clog2(FIFO_DEPTH + 1);
    localparam int TRL_D = 4;
    localparam int TW    = $clog2(TRL_D + 1);

    // ---------------- row buffer ----------------
    logic               rd_avail, rd_en, rd_release;
    logic [AW-1:0]      rd_addr;
    logic [127:0]       rd_data;
    logic signed [31:0] rd_max;

    op_row_buffer #(.LEN_MAX(LEN_MAX), .SUM_W(44)) u_buf (
        .clk, .rst_n, .len,
        .in_valid, .in_ready, .in_data,
        .rd_avail, .rd_sum(), .rd_max, .rd_min(),
        .rd_en, .rd_addr, .rd_data, .rd_release,
        .st_sel(1'b0), .st_full(), .st_max(), .st_min()
    );

    // ---------------- geometry ----------------
    logic [AW:0]  last_beat;
    logic [2:0]   last_lanes;
    logic [9:0]   code_beats;
    assign last_beat  = (AW+1)'((len + 11'd3) >> 2) - 1'b1;
    assign last_lanes = (len[1:0] == 2'd0) ? 3'd4 : {1'b0, len[1:0]};
    assign code_beats = 10'((len + 11'd15) >> 4);

    // ---------------- control ----------------
    typedef enum logic {S_IDLE, S_PASS} state_t;
    state_t        state;
    logic [AW:0]   beat;
    logic          issue, row_go, code_pop, trl_pop;
    logic [CW-1:0] cused;
    logic [TW-1:0] tused;
    logic signed [31:0] peak;

    assign row_go     = (state == S_IDLE) && rd_avail && (tused < TW'(TRL_D));
    assign issue      = (state == S_PASS) && (cused < CW'(FIFO_DEPTH));
    assign rd_en      = issue;
    assign rd_addr    = beat[AW-1:0];
    assign rd_release = issue && (beat == last_beat);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state <= S_IDLE;
            beat  <= '0;
        end
        else case (state)
            S_IDLE: if (row_go) begin
                state <= S_PASS;
                beat  <= '0;
            end
            S_PASS: if (issue) begin
                beat <= beat + 1'b1;
                if (beat == last_beat) state <= S_IDLE;
            end
            default: state <= S_IDLE;
        endcase
    end
    always_ff @(posedge clk) if (row_go) peak <= rd_max;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            cused <= '0;
            tused <= '0;
        end
        else begin
            cused <= cused + CW'(issue && (beat[1:0] == 2'd3 || beat == last_beat))
                           - CW'(code_pop);
            tused <= tused + TW'(row_go) - TW'(trl_pop);
        end
    end

    // ---------------- exponent pipeline ----------------
    // tags: during cycle issue + k the tag sits in index k - 1
    localparam int PL = 10;
    logic [PL:0]        tv;
    logic [1:0]         tq [PL+1];
    logic               tl [PL+1], tf [PL+1];
    logic signed [31:0] tp [3];

    always_ff @(posedge clk) begin
        if (!rst_n) tv <= '0;
        else        tv <= {tv[PL-1:0], issue};
    end
    always_ff @(posedge clk) begin
        tq[0] <= beat[1:0];
        tl[0] <= (beat == last_beat);
        tf[0] <= (beat == 0);
        tp[0] <= peak;
        for (int i = 1; i <= PL; i++) begin
            tq[i] <= tq[i-1];
            tl[i] <= tl[i-1];
            tf[i] <= tf[i-1];
        end
        tp[1] <= tp[0];
        tp[2] <= tp[1];
    end

    logic [7:0]  code10 [4];
    logic [15:0] e9 [4];
    for (genvar l = 0; l < 4; l++) begin : lane
        logic [20:0] t3;
        (* use_dsp = "yes" *) logic [36:0] p4, p5;
        logic [21:0] w6;
        logic [5:0]  i7, i8;
        logic [8:0]  a7;
        logic [15:0] x8;
        logic        k3, k4, k5, k6, k7, k8;
        logic signed [32:0] d;
        assign d = 33'(tp[1]) - 33'($signed(rd_data[32*l +: 32]));
        always_ff @(posedge clk) begin
            // 3: t, clamped (rd_data valid, tags in [1])
            t3 <= (d >= 33'sd1048576) ? 21'd1048576 : 21'(d);
            k3 <= !tl[1] || (l < last_lanes);
            // 4, 5: t * log2(e)
            p4 <= t3 * 37'd47274;
            p5 <= p4;
            {k4, k5} <= {k3, k4};
            // 6: rshift 15
            w6 <= 22'((p5 + 37'd16384) >> 15);
            k6 <= k5;
            // 7: integer part, table index
            i7 <= 6'(w6 >> 16);
            a7 <= 9'((17'(w6[15:0]) + 17'd128) >> 8);
            k7 <= k6;
            // 8: ROM
            x8 <= exp2_rom(a7);
            i8 <= i7;
            k8 <= k7;
            // 9: shift
            e9[l] <= (!k8 || i8 >= 6'd16) ? 16'd0 : (x8 >> i8);
            // 10: code
            code10[l] <= 8'(((23'(e9[l]) << 7) - 23'(e9[l]) + 23'd16384) >> 15);
        end
    end

    // 10: beat sum of e;  11: row total, pack
    logic [17:0]   es10;
    logic [EW-1:0] total, total_nxt;
    always_ff @(posedge clk) es10 <= 18'(e9[0]) + 18'(e9[1]) + 18'(e9[2]) + 18'(e9[3]);
    assign total_nxt = (tf[9] ? EW'(0) : total) + EW'(es10);
    always_ff @(posedge clk) if (tv[9]) total <= total_nxt;

    logic [127:0] pack, pack_nxt;
    logic         code_wr;
    always_comb begin
        pack_nxt = (tq[9] == 2'd0) ? '0 : pack;
        for (int l = 0; l < 4; l++) pack_nxt[8*(4*tq[9] + l) +: 8] = code10[l];
    end
    assign code_wr = tv[9] && (tq[9] == 2'd3 || tl[9]);
    always_ff @(posedge clk) if (tv[9]) pack <= pack_nxt;

    // 12..18: 1/(127 E)
    logic          rc_valid, rv_valid;
    logic [EW+6:0] rc_value;
    logic [EW-1:0] rc_total, rv_total;
    logic [16:0]   rv_m;
    logic signed [7:0] rv_n;
    always_ff @(posedge clk) begin
        if (!rst_n) rc_valid <= 1'b0;
        else        rc_valid <= tv[9] && tl[9];
        rc_value <= ((EW+7)'(total_nxt) << 7) - (EW+7)'(total_nxt);
        rc_total <= total_nxt;
    end

    recip_unit #(.VW(EW + 7), .FRAC(15), .TAG_WIDTH(EW)) u_recip (
        .clk, .rst_n,
        .in_valid(rc_valid), .in_value(rc_value), .in_tag(rc_total),
        .out_valid(rv_valid), .out_m(rv_m), .out_n(rv_n), .out_tag(rv_total)
    );

    // ---------------- FIFOs and output order ----------------
    logic         code_empty, trl_empty;
    logic [127:0] code_head;
    logic [EW+24:0] trl_head;
    logic [9:0]   out_beat;
    logic         in_trailer;

    sync_fifo #(.DATA_WIDTH(128), .DEPTH(FIFO_DEPTH)) u_codes (
        .clk, .rst_n,
        .wr_en(code_wr), .wr_data(pack_nxt),
        .rd_en(code_pop), .rd_data(code_head),
        .full(), .empty(code_empty), .level()
    );

    sync_fifo #(.DATA_WIDTH(EW + 25), .DEPTH(TRL_D)) u_trailer (
        .clk, .rst_n,
        .wr_en(rv_valid), .wr_data({rv_total, rv_m, rv_n}),
        .rd_en(trl_pop), .rd_data(trl_head),
        .full(), .empty(trl_empty), .level()
    );

    assign in_trailer = (out_beat == code_beats);
    assign out_valid  = in_trailer ? !trl_empty : !code_empty;
    assign out_data   = in_trailer
        ? {32'd0, 32'($signed(trl_head[7:0])), 32'(trl_head[24:8]), 32'(trl_head[EW+24:25])}
        : code_head;
    assign code_pop   = out_ready && !in_trailer && !code_empty;
    assign trl_pop    = out_ready && in_trailer && !trl_empty;

    always_ff @(posedge clk) begin
        if (!rst_n)        out_beat <= '0;
        else if (trl_pop)  out_beat <= '0;
        else if (code_pop) out_beat <= out_beat + 1'b1;
    end
endmodule
