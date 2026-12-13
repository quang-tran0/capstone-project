`timescale 1ns/1ps

// GELU of four Q.16 values per beat (utils/gelu.py gelu_fixed, bit-exact):
//
//   a = clip(rshift(x, 10) + 512, 0, 1023)      Phi table on [-8, 8), step 2**-6
//   y = rshift(x * Phi[a], 15)                  Phi in Q.15, y in Q.16
//   rshift(v, s) = (v + 2**(s-1)) >>> s
//
// |y| <= |x| + 1, so y always fits 32 bits. Every lane is converted, padding lanes included.
// Pipeline of LATENCY = 6 stages without stall; the results go into an output FIFO, and an
// input beat is accepted only while the FIFO has room for everything in flight (credit), so
// the pipeline never has to stop.
//   1 r = rshift(x, 10)      2 a = clip(r + 512)      3 Phi[a] (ROM)
//   4, 5 x * Phi (DSP)       6 rshift by 15
//
// Spec: docs/hw/op_engine.md (GELU Unit, GE1-GE4).
module gelu_unit #(
    parameter int FIFO_DEPTH = 16
) (
    input  logic         clk,
    input  logic         rst_n,

    input  logic         in_valid,
    output logic         in_ready,
    input  logic [127:0] in_data,

    output logic         out_valid,
    input  logic         out_ready,
    output logic [127:0] out_data
);
    import ops_lut_pkg::*;

    localparam int LANES   = 4;
    localparam int LATENCY = 6;
    localparam int CW      = $clog2(FIFO_DEPTH + 1);

    // ---------------- credit ----------------
    logic          accept, pop;
    logic [CW-1:0] used;            // beats in the pipeline and the FIFO
    assign in_ready = (used < CW'(FIFO_DEPTH));
    assign accept   = in_valid && in_ready;
    assign pop      = out_valid && out_ready;

    always_ff @(posedge clk) begin
        if (!rst_n) used <= '0;
        else        used <= used + CW'(accept) - CW'(pop);
    end

    logic [LATENCY:1] v;
    always_ff @(posedge clk) begin
        if (!rst_n) v <= '0;
        else        v <= {v[LATENCY-1:1], accept};
    end

    // ---------------- lanes ----------------
    logic [127:0] y6;

    for (genvar l = 0; l < LANES; l++) begin : lane
        logic signed [31:0] x0, x1, x2, x3;
        logic signed [22:0] r1;                     // rshift(x, 10)
        logic        [9:0]  a2;
        logic        [15:0] phi3;
        (* use_dsp = "yes" *) logic signed [48:0] p4, p5;
        logic signed [23:0] t2;

        assign x0 = in_data[32*l +: 32];
        assign t2 = 24'(r1) + 24'sd512;

        always_ff @(posedge clk) begin
            // 1
            x1 <= x0;
            r1 <= 23'((33'(x0) + 33'sd512) >>> 10);
            // 2
            x2 <= x1;
            a2 <= (t2 < 0) ? 10'd0 : (t2 > 24'sd1023) ? 10'd1023 : t2[9:0];
            // 3
            x3   <= x2;
            phi3 <= phi_rom(a2);
            // 4, 5
            p4 <= x3 * $signed({1'b0, phi3});
            p5 <= p4;
            // 6
            y6[32*l +: 32] <= 32'((p5 + 49'sd16384) >>> 15);
        end
    end

    // ---------------- output FIFO ----------------
    logic empty;
    sync_fifo #(.DATA_WIDTH(128), .DEPTH(FIFO_DEPTH)) u_fifo (
        .clk, .rst_n,
        .wr_en(v[LATENCY]), .wr_data(y6),
        .rd_en(out_ready), .rd_data(out_data),
        .full(), .empty, .level()
    );
    assign out_valid = !empty;
endmodule
