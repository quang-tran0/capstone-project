`timescale 1ns/1ps

// Rescale of one accumulator to Q.16, one element per cycle (spec Eq. 3.1):
//
//   C = rshift(acc * m_row * m_col, s_row + n_col) + bias
//   rshift(v, s) = (v + 2**(s-1)) >>> s  for s > 0   (round half up)
//                = v << -s               for s <= 0
//
// Bit-exact with gemm_job / Scale.rescale in model/golden. One instance per
// array column. Pipeline of LATENCY = 7 stages:
//   1  m = m_row * m_col, s = s_row + n_col, input registers
//   2  p = acc * m          (26 x 27 bits, DSP)
//   3  p register           (DSP pipeline register)
//   4  r = p + 2**(s-1)     (rounding constant, s > 0)
//   5  coarse shift by a multiple of 8
//   6  fine shift by 0..7
//   7  C = q + bias, overflow
// The whole pipeline advances when the output register is empty or taken
// (out_ready); in_ready = that condition. A TAG travels with each element.
// overflow = C does not fit 32 signed bits, or the input is outside the job
// ranges: acc does not fit ACC_USED bits or s = s_row + n_col is outside
// [S_MIN, S_MAX] (then out_data is not specified).
//
// Spec: docs/hw/rescale_unit.md (RS1-RS7).
module rescale_unit #(
    parameter int TAG_WIDTH = 1
) (
    input  logic                 clk,
    input  logic                 rst_n,

    input  logic                 in_valid,
    output logic                 in_ready,
    input  logic signed [31:0]   acc,
    input  logic        [19:0]   m_row,
    input  logic signed [6:0]    s_row,
    input  logic        [6:0]    m_col,
    input  logic        [4:0]    n_col,
    input  logic signed [31:0]   bias,
    input  logic [TAG_WIDTH-1:0] in_tag,

    output logic                 out_valid,
    input  logic                 out_ready,
    output logic signed [31:0]   out_data,
    output logic                 out_overflow,
    output logic [TAG_WIDTH-1:0] out_tag
);
    localparam int LATENCY  = 7;
    localparam int ACC_USED = 26;       // |acc| <= 1536 * 128^2 < 2**25
    localparam int M_W      = 27;       // m_row * m_col < 2**27
    localparam int P_W      = ACC_USED + M_W + 1;   // signed product, 54 bits
    localparam int R_W      = 64;       // p + 2**60 for s = 61
    localparam int Q_W      = 72;       // p << 16 for s = -16
    localparam int S_MIN    = -16;
    localparam int S_MAX    = 61;

    logic adv;
    logic [LATENCY:1] v;                // valid of each stage
    assign adv      = !v[LATENCY] || out_ready;
    assign in_ready = adv;
    assign out_valid = v[LATENCY];

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            v <= '0;
        end else if (adv) begin
            v <= {v[LATENCY-1:1], in_valid};
        end
    end

    // ---------------- stage 1 ----------------
    logic signed [ACC_USED-1:0] acc1;
    logic        [M_W-1:0]      m1;
    logic signed [7:0]          s1;
    logic signed [31:0]         bias1;
    logic                       bad1;       // input outside the job ranges
    logic signed [7:0]          s_in;
    assign s_in = s_row + $signed({1'b0, n_col});
    logic [TAG_WIDTH-1:0]       tag1;
    always_ff @(posedge clk) begin
        if (adv) begin
            acc1  <= acc[ACC_USED-1:0];
            bad1  <= (acc[31:ACC_USED-1] != {(32-ACC_USED+1){acc[31]}})
                     || s_in < S_MIN || s_in > S_MAX;
            m1    <= m_row * m_col;
            s1    <= s_in;
            bias1 <= bias;
            tag1  <= in_tag;
        end
    end

    // ---------------- stages 2, 3: product ----------------
    (* use_dsp = "yes" *) logic signed [P_W-1:0] p2, p3;
    logic signed [7:0]    s2, s3;
    logic signed [31:0]   bias2, bias3;
    logic                 bad2, bad3;
    logic [TAG_WIDTH-1:0] tag2, tag3;
    always_ff @(posedge clk) begin
        if (adv) begin
            p2 <= acc1 * $signed({1'b0, m1});
            p3 <= p2;
            {s2, bias2, bad2, tag2} <= {s1, bias1, bad1, tag1};
            {s3, bias3, bad3, tag3} <= {s2, bias2, bad2, tag2};
        end
    end

    // ---------------- stage 4: rounding constant ----------------
    logic signed [R_W-1:0] r4;
    logic                  right4;      // 1: shift right by s, 0: shift left by -s
    logic        [6:0]     amount4;     // |s|, 0..61
    logic signed [31:0]    bias4;
    logic                  bad4;
    logic [TAG_WIDTH-1:0]  tag4;
    always_ff @(posedge clk) begin
        if (adv) begin
            right4  <= s3 > 0;
            amount4 <= (s3 > 0) ? 7'(s3) : 7'(-s3);
            r4      <= R_W'(p3) + ((s3 > 0) ? (R_W'(1) << (s3 - 1)) : '0);
            {bias4, bad4, tag4} <= {bias3, bad3, tag3};
        end
    end

    // ---------------- stages 5, 6: barrel shifter ----------------
    logic signed [Q_W-1:0] x5, q6;
    logic                  right5;
    logic        [2:0]     fine5;
    logic signed [31:0]    bias5, bias6;
    logic                  bad5, bad6;
    logic [TAG_WIDTH-1:0]  tag5, tag6;
    always_ff @(posedge clk) begin
        if (adv) begin
            // coarse: multiple of 8
            x5     <= right4 ? (Q_W'(r4) >>> {amount4[6:3], 3'b000})
                             : (Q_W'(r4) <<  {amount4[6:3], 3'b000});
            right5 <= right4;
            fine5  <= amount4[2:0];
            {bias5, bad5, tag5} <= {bias4, bad4, tag4};
            // fine: 0..7
            q6     <= right5 ? (x5 >>> fine5) : (x5 << fine5);
            {bias6, bad6, tag6} <= {bias5, bad5, tag5};
        end
    end

    // ---------------- stage 7: bias, overflow ----------------
    logic signed [Q_W:0] c7;
    assign c7 = q6 + bias6;
    always_ff @(posedge clk) begin
        if (adv) begin
            out_data     <= c7[31:0];
            out_overflow <= bad6 || (c7[Q_W:31] != {(Q_W-30){c7[31]}});
            out_tag      <= tag6;
        end
    end
endmodule
