`timescale 1ns/1ps

// Reciprocal of a positive integer as a scale m * 2**-n (utils/reciprocal.py
// reciprocal_fixed, bit-exact). The value is v * 2**-FRAC.
//
//   e = bitlen(v) - 1;  u = v normalised to [2**16, 2**17)      (u = v * 2**(16-e))
//   y = R[u / 2**8 - 256]                                       ROM, 1/u in Q.16
//   y = y * (2**17 - (u * y >> 16)) >> 16                       one Newton step
//   m = y (17 bits),  n = e + 16 - FRAC
//
// Pipeline of LATENCY = 7 stages without stall; a TAG travels with each value.
// v = 0 is not allowed (the softmax total is at least 2**15).
//
// Spec: docs/hw/op_engine.md (Softmax Unit, SM5).
module recip_unit #(
    parameter int VW        = 33,
    parameter int FRAC      = 15,
    parameter int TAG_WIDTH = 1
) (
    input  logic                 clk,
    input  logic                 rst_n,
    input  logic                 in_valid,
    input  logic [VW-1:0]        in_value,
    input  logic [TAG_WIDTH-1:0] in_tag,
    output logic                 out_valid,
    output logic [16:0]          out_m,
    output logic signed [7:0]    out_n,
    output logic [TAG_WIDTH-1:0] out_tag
);
    import ops_lut_pkg::*;

    localparam int LATENCY = 7;
    localparam int EW      = $clog2(VW);

    logic [LATENCY:1] v;
    always_ff @(posedge clk) begin
        if (!rst_n) v <= '0;
        else        v <= {v[LATENCY-1:1], in_valid};
    end
    assign out_valid = v[LATENCY];

    logic [TAG_WIDTH-1:0] tag [1:LATENCY];
    logic signed [7:0]    n   [2:LATENCY];

    // 1: leading one
    logic [VW-1:0] v1;
    logic [EW-1:0] e1;
    always_ff @(posedge clk) begin
        v1 <= in_value;
        e1 <= '0;
        for (int b = 0; b < VW; b++) if (in_value[b]) e1 <= EW'(b);
    end

    // 2: normalise
    logic [16:0] u2;
    always_ff @(posedge clk) begin
        u2 <= (e1 >= 16) ? 17'(v1 >> (e1 - 16)) : 17'(v1 << (16 - e1));
    end

    // 3: ROM
    logic [16:0] u3, y3;
    always_ff @(posedge clk) begin
        u3 <= u2;
        y3 <= recip_rom(u2[15:8]);
    end

    // 4, 5: u * y
    (* use_dsp = "yes" *) logic [33:0] p4;
    logic [16:0] y4, y5;
    logic [17:0] d5;
    always_ff @(posedge clk) begin
        p4 <= u3 * y3;
        y4 <= y3;
        d5 <= 18'(19'h20000 - 19'(p4 >> 16));
        y5 <= y4;
    end

    // 6, 7: y * d >> 16
    (* use_dsp = "yes" *) logic [34:0] q6;
    always_ff @(posedge clk) begin
        q6    <= y5 * d5;
        out_m <= 17'(q6 >> 16);
    end

    // side registers
    always_ff @(posedge clk) begin
        tag[1] <= in_tag;
        for (int i = 2; i <= LATENCY; i++) tag[i] <= tag[i-1];
        n[2] <= 8'(e1) + 8'(16 - FRAC);
        for (int i = 3; i <= LATENCY; i++) n[i] <= n[i-1];
    end
    assign out_n   = n[LATENCY];
    assign out_tag = tag[LATENCY];
endmodule
