`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL) for the LayerNorm unit, rows of up to 384.
// Registers every input and every output, so all paths are timed register to register.
module layernorm_unit_ooc (
    input  logic clk,
    input  logic rst_n,
    input  logic [10:0] len,
    input  logic par_wr_en,
    input  logic par_wr_sel,
    input  logic [6:0] par_wr_addr,
    input  logic [127:0] par_wr_data,
    input  logic in_valid,
    output logic in_ready,
    input  logic [127:0] in_data,
    output logic out_valid,
    input  logic out_ready,
    output logic [127:0] out_data,
    output logic overflow
);
    logic rst_n_q;
    logic [10:0] len_q;
    logic par_wr_en_q;
    logic par_wr_sel_q;
    logic [6:0] par_wr_addr_q;
    logic [127:0] par_wr_data_q;
    logic in_valid_q;
    logic in_ready_d;
    logic [127:0] in_data_q;
    logic out_valid_d;
    logic out_ready_q;
    logic [127:0] out_data_d;
    logic overflow_d;
    always_ff @(posedge clk) begin
        rst_n_q <= rst_n;
        len_q <= len;
        par_wr_en_q <= par_wr_en;
        par_wr_sel_q <= par_wr_sel;
        par_wr_addr_q <= par_wr_addr;
        par_wr_data_q <= par_wr_data;
        in_valid_q <= in_valid;
        in_ready <= in_ready_d;
        in_data_q <= in_data;
        out_valid <= out_valid_d;
        out_ready_q <= out_ready;
        out_data <= out_data_d;
        overflow <= overflow_d;
    end
    layernorm_unit #(.LEN_MAX(384)) u_dut (
        .clk,
        .rst_n(rst_n_q),
        .len(len_q),
        .par_wr_en(par_wr_en_q),
        .par_wr_sel(par_wr_sel_q),
        .par_wr_addr(par_wr_addr_q),
        .par_wr_data(par_wr_data_q),
        .in_valid(in_valid_q),
        .in_ready(in_ready_d),
        .in_data(in_data_q),
        .out_valid(out_valid_d),
        .out_ready(out_ready_q),
        .out_data(out_data_d),
        .overflow(overflow_d)
    );
endmodule
