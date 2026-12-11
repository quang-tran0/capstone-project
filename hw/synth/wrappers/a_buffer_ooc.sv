`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL). Registers every input (as
// gemm_loader / gemm_ctrl will) and every output (as gemm_tile's beat register
// will), so all paths are timed register to register.
module a_buffer_ooc #(
    parameter int WIDTH = 128, parameter int DEPTH = 12288, parameter int TAG_WIDTH = 1,
    localparam int AW = $clog2(DEPTH)
) (
    input  logic clk, rst_n,
    input  logic wr_en, input logic [AW-1:0] wr_addr, input logic [WIDTH-1:0] wr_data,
    input  logic rd_req_valid, output logic rd_req_ready,
    input  logic [AW-1:0] rd_addr, input logic [TAG_WIDTH-1:0] rd_tag_in,
    output logic rd_valid, input logic rd_ready,
    output logic [WIDTH-1:0] rd_data, output logic [TAG_WIDTH-1:0] rd_tag
);
    logic rst_n_q, wr_en_q, req_q, ready_q;
    logic [AW-1:0] wa_q, ra_q;
    logic [WIDTH-1:0] wd_q;
    logic [TAG_WIDTH-1:0] tag_q;
    logic req_ready_d, valid_d;
    logic [WIDTH-1:0] data_d;
    logic [TAG_WIDTH-1:0] tag_d;
    always_ff @(posedge clk) begin
        {rst_n_q, wr_en_q, req_q, ready_q, wa_q, ra_q, wd_q, tag_q} <=
            {rst_n, wr_en, rd_req_valid, rd_ready, wr_addr, rd_addr, wr_data, rd_tag_in};
        {rd_req_ready, rd_valid, rd_data, rd_tag} <= {req_ready_d, valid_d, data_d, tag_d};
    end
    a_buffer #(.WIDTH(WIDTH), .DEPTH(DEPTH), .TAG_WIDTH(TAG_WIDTH)) u_buf (
        .clk, .rst_n(rst_n_q), .wr_en(wr_en_q), .wr_addr(wa_q), .wr_data(wd_q),
        .rd_req_valid(req_q), .rd_req_ready(req_ready_d), .rd_addr(ra_q), .rd_tag_in(tag_q),
        .rd_valid(valid_d), .rd_ready(ready_q), .rd_data(data_d), .rd_tag(tag_d));
endmodule
