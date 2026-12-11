`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL). Registers every input and output,
// so all paths are timed register to register.
module b_tile_buffer_ooc #(
    parameter int WIDTH = 128, parameter int BANK_DEPTH = 2048, parameter int TAG_WIDTH = 1,
    localparam int AW = $clog2(BANK_DEPTH)
) (
    input  logic clk, rst_n,
    output logic wr_bank_ready, input logic wr_en, input logic [AW-1:0] wr_addr,
    input  logic [WIDTH-1:0] wr_data, input logic wr_commit,
    output logic rd_tile_valid, input logic rd_release,
    input  logic rd_req_valid, output logic rd_req_ready,
    input  logic [AW-1:0] rd_addr, input logic [TAG_WIDTH-1:0] rd_tag_in,
    output logic rd_valid, input logic rd_ready,
    output logic [WIDTH-1:0] rd_data, output logic [TAG_WIDTH-1:0] rd_tag
);
    logic rst_n_q, wr_en_q, commit_q, release_q, req_q, ready_q;
    logic [AW-1:0] wa_q, ra_q;
    logic [WIDTH-1:0] wd_q;
    logic [TAG_WIDTH-1:0] tag_q;
    logic bank_ready_d, tile_valid_d, req_ready_d, valid_d;
    logic [WIDTH-1:0] data_d;
    logic [TAG_WIDTH-1:0] tag_d;
    always_ff @(posedge clk) begin
        {rst_n_q, wr_en_q, commit_q, release_q, req_q, ready_q, wa_q, ra_q, wd_q, tag_q} <=
            {rst_n, wr_en, wr_commit, rd_release, rd_req_valid, rd_ready, wr_addr, rd_addr,
             wr_data, rd_tag_in};
        {wr_bank_ready, rd_tile_valid, rd_req_ready, rd_valid, rd_data, rd_tag} <=
            {bank_ready_d, tile_valid_d, req_ready_d, valid_d, data_d, tag_d};
    end
    b_tile_buffer #(.WIDTH(WIDTH), .BANK_DEPTH(BANK_DEPTH), .TAG_WIDTH(TAG_WIDTH)) u_buf (
        .clk, .rst_n(rst_n_q), .wr_bank_ready(bank_ready_d), .wr_en(wr_en_q), .wr_addr(wa_q),
        .wr_data(wd_q), .wr_commit(commit_q), .rd_tile_valid(tile_valid_d),
        .rd_release(release_q), .rd_req_valid(req_q), .rd_req_ready(req_ready_d),
        .rd_addr(ra_q), .rd_tag_in(tag_q), .rd_valid(valid_d), .rd_ready(ready_q),
        .rd_data(data_d), .rd_tag(tag_d));
endmodule
