`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL) for a row buffer of 1536 elements.
// Registers every input and every output, so all paths are timed register to register.
module op_row_buffer_ooc (
    input  logic clk,
    input  logic rst_n,
    input  logic [10:0] len,
    input  logic in_valid,
    output logic in_ready,
    input  logic [127:0] in_data,
    output logic rd_avail,
    output logic [43:0] rd_sum,
    output logic [31:0] rd_max,
    output logic [31:0] rd_min,
    input  logic rd_en,
    input  logic [8:0] rd_addr,
    output logic [127:0] rd_data,
    input  logic rd_release,
    input  logic st_sel,
    output logic st_full,
    output logic [31:0] st_max,
    output logic [31:0] st_min
);
    logic rst_n_q;
    logic [10:0] len_q;
    logic in_valid_q;
    logic in_ready_d;
    logic [127:0] in_data_q;
    logic rd_avail_d;
    logic [43:0] rd_sum_d;
    logic [31:0] rd_max_d;
    logic [31:0] rd_min_d;
    logic rd_en_q;
    logic [8:0] rd_addr_q;
    logic [127:0] rd_data_d;
    logic rd_release_q;
    logic st_sel_q;
    logic st_full_d;
    logic [31:0] st_max_d;
    logic [31:0] st_min_d;
    always_ff @(posedge clk) begin
        rst_n_q <= rst_n;
        len_q <= len;
        in_valid_q <= in_valid;
        in_ready <= in_ready_d;
        in_data_q <= in_data;
        rd_avail <= rd_avail_d;
        rd_sum <= rd_sum_d;
        rd_max <= rd_max_d;
        rd_min <= rd_min_d;
        rd_en_q <= rd_en;
        rd_addr_q <= rd_addr;
        rd_data <= rd_data_d;
        rd_release_q <= rd_release;
        st_sel_q <= st_sel;
        st_full <= st_full_d;
        st_max <= st_max_d;
        st_min <= st_min_d;
    end
    op_row_buffer #(.LEN_MAX(1536)) u_dut (
        .clk,
        .rst_n(rst_n_q),
        .len(len_q),
        .in_valid(in_valid_q),
        .in_ready(in_ready_d),
        .in_data(in_data_q),
        .rd_avail(rd_avail_d),
        .rd_sum(rd_sum_d),
        .rd_max(rd_max_d),
        .rd_min(rd_min_d),
        .rd_en(rd_en_q),
        .rd_addr(rd_addr_q),
        .rd_data(rd_data_d),
        .rd_release(rd_release_q),
        .st_sel(st_sel_q),
        .st_full(st_full_d),
        .st_max(st_max_d),
        .st_min(st_min_d)
    );
endmodule
