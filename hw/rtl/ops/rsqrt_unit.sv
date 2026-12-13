`timescale 1ns/1ps

// Reciprocal square root of a positive integer as a scale m * 2**-n (utils/rsqrt.py
// rsqrt_fixed with an integer input, bit-exact).
//
//   e = bitlen(v) - 1 rounded down to even;  u = v * 2**(16-e) in [2**16, 2**18)
//   y = R[u / 2**8 - 256]                               ROM, 1/sqrt(u) in Q.16
//   y = y * (3 * 2**16 - (u * (y*y >> 16) >> 16)) >> 17     one Newton step
//   m = y (17 bits),  n = e/2 + 16
//
// Pipeline of LATENCY = 9 stages without stall. v = 0 is not allowed (the LayerNorm
// handles a constant row before).
//
// Spec: docs/hw/op_engine.md (LayerNorm Unit, LN4).
module rsqrt_unit #(
    parameter int VW = 48
) (
    input  logic              clk,
    input  logic              rst_n,
    input  logic              in_valid,
    input  logic [VW-1:0]     in_value,
    output logic              out_valid,
    output logic [16:0]       out_m,
    output logic [5:0]        out_n
);
    import ops_lut_pkg::*;

    localparam int LATENCY = 9;
    localparam int EW      = $clog2(VW);

    logic [LATENCY:1] v;
    always_ff @(posedge clk) begin
        if (!rst_n) v <= '0;
        else        v <= {v[LATENCY-1:1], in_valid};
    end
    assign out_valid = v[LATENCY];

    // 1: leading one, rounded down to even
    logic [VW-1:0] v1;
    logic [EW-1:0] e1;
    always_ff @(posedge clk) begin
        v1 <= in_value;
        e1 <= '0;
        for (int b = 0; b < VW; b++) if (in_value[b]) e1 <= EW'(b & ~1);
    end

    // 2: normalise
    logic [17:0] u2;
    logic [5:0]  n [2:LATENCY];
    always_ff @(posedge clk) begin
        u2   <= (e1 >= 16) ? 18'(v1 >> (e1 - 16)) : 18'(v1 << (16 - e1));
        n[2] <= 6'(e1 >> 1) + 6'd16;
        for (int i = 3; i <= LATENCY; i++) n[i] <= n[i-1];
    end

    // 3: ROM
    logic [17:0] u3, u4, u5, u6, u7;
    logic [16:0] y3, y4, y5, y6, y7, y8;
    always_ff @(posedge clk) begin
        u3 <= u2;
        y3 <= rsqrt_rom(10'(u2[17:8] - 10'd256));
        {u4, u5, u6, u7} <= {u3, u4, u5, u6};
        {y4, y5, y6, y7, y8} <= {y3, y4, y5, y6, y7};
    end

    // 4: y * y          5: >> 16, register     6: u * y2       7: >> 16, 3 * 2**16 - err
    (* use_dsp = "yes" *) logic [33:0] yy4;
    logic [17:0] y2_5;
    (* use_dsp = "yes" *) logic [35:0] ue6;
    logic [19:0] d7;
    always_ff @(posedge clk) begin
        yy4  <= y3 * y3;
        y2_5 <= 18'(yy4 >> 16);
        ue6  <= u5 * y2_5;
        d7   <= 20'(21'h30000 - 21'(ue6 >> 16));
    end

    // 8: y * d          9: >> 17
    (* use_dsp = "yes" *) logic [36:0] q8;
    always_ff @(posedge clk) begin
        q8    <= y7 * d7;
        out_m <= 17'(q8 >> 17);
    end
    assign out_n = n[LATENCY];
endmodule
