`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL) for the rsqrt of the LayerNorm unit.
// Registers every input and every output, so all paths are timed register to register.
module rsqrt_unit_ooc (
    input  logic clk,
    input  logic rst_n,
    input  logic in_valid,
    input  logic [47:0] in_value,
    output logic out_valid,
    output logic [16:0] out_m,
    output logic [5:0] out_n
);
    logic rst_n_q;
    logic in_valid_q;
    logic [47:0] in_value_q;
    logic out_valid_d;
    logic [16:0] out_m_d;
    logic [5:0] out_n_d;
    always_ff @(posedge clk) begin
        rst_n_q <= rst_n;
        in_valid_q <= in_valid;
        in_value_q <= in_value;
        out_valid <= out_valid_d;
        out_m <= out_m_d;
        out_n <= out_n_d;
    end
    rsqrt_unit #(.VW(48)) u_dut (
        .clk,
        .rst_n(rst_n_q),
        .in_valid(in_valid_q),
        .in_value(in_value_q),
        .out_valid(out_valid_d),
        .out_m(out_m_d),
        .out_n(out_n_d)
    );
endmodule
