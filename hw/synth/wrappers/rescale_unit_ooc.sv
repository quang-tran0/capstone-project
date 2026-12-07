`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL). Registers every input, as the
// array drain / scale registers will in gemm_tile, and every output, so all
// paths are timed register to register.
module rescale_unit_ooc #(
    parameter int TAG_WIDTH = 5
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
    logic                 rst_n_q, in_valid_q, out_ready_q;
    logic signed [31:0]   acc_q, bias_q;
    logic        [19:0]   m_row_q;
    logic signed [6:0]    s_row_q;
    logic        [6:0]    m_col_q;
    logic        [4:0]    n_col_q;
    logic [TAG_WIDTH-1:0] tag_q;
    logic                 in_ready_d, out_valid_d, ovf_d;
    logic signed [31:0]   data_d;
    logic [TAG_WIDTH-1:0] tag_d;

    always_ff @(posedge clk) begin
        {rst_n_q, in_valid_q, out_ready_q} <= {rst_n, in_valid, out_ready};
        {acc_q, bias_q, m_row_q, s_row_q, m_col_q, n_col_q, tag_q} <=
            {acc, bias, m_row, s_row, m_col, n_col, in_tag};
        {in_ready, out_valid, out_data, out_overflow, out_tag} <=
            {in_ready_d, out_valid_d, data_d, ovf_d, tag_d};
    end

    rescale_unit #(.TAG_WIDTH(TAG_WIDTH)) u_rescale (
        .clk(clk), .rst_n(rst_n_q),
        .in_valid(in_valid_q), .in_ready(in_ready_d),
        .acc(acc_q), .m_row(m_row_q), .s_row(s_row_q), .m_col(m_col_q), .n_col(n_col_q),
        .bias(bias_q), .in_tag(tag_q),
        .out_valid(out_valid_d), .out_ready(out_ready_q), .out_data(data_d),
        .out_overflow(ovf_d), .out_tag(tag_d)
    );
endmodule
