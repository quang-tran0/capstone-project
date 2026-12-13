`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL) for the reciprocal of the softmax unit.
// Registers every input and every output, so all paths are timed register to register.
module recip_unit_ooc (
    input  logic clk,
    input  logic rst_n,
    input  logic in_valid,
    input  logic [32:0] in_value,
    input  logic [25:0] in_tag,
    output logic out_valid,
    output logic [16:0] out_m,
    output logic [7:0] out_n,
    output logic [25:0] out_tag
);
    logic rst_n_q;
    logic in_valid_q;
    logic [32:0] in_value_q;
    logic [25:0] in_tag_q;
    logic out_valid_d;
    logic [16:0] out_m_d;
    logic [7:0] out_n_d;
    logic [25:0] out_tag_d;
    always_ff @(posedge clk) begin
        rst_n_q <= rst_n;
        in_valid_q <= in_valid;
        in_value_q <= in_value;
        in_tag_q <= in_tag;
        out_valid <= out_valid_d;
        out_m <= out_m_d;
        out_n <= out_n_d;
        out_tag <= out_tag_d;
    end
    recip_unit #(.VW(33), .FRAC(15), .TAG_WIDTH(26)) u_dut (
        .clk,
        .rst_n(rst_n_q),
        .in_valid(in_valid_q),
        .in_value(in_value_q),
        .in_tag(in_tag_q),
        .out_valid(out_valid_d),
        .out_m(out_m_d),
        .out_n(out_n_d),
        .out_tag(out_tag_d)
    );
endmodule
