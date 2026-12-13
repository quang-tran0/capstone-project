`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL) for four GELU lanes with their output FIFO.
// Registers every input and every output, so all paths are timed register to register.
module gelu_unit_ooc (
    input  logic clk,
    input  logic rst_n,
    input  logic in_valid,
    output logic in_ready,
    input  logic [127:0] in_data,
    output logic out_valid,
    input  logic out_ready,
    output logic [127:0] out_data
);
    logic rst_n_q;
    logic in_valid_q;
    logic in_ready_d;
    logic [127:0] in_data_q;
    logic out_valid_d;
    logic out_ready_q;
    logic [127:0] out_data_d;
    always_ff @(posedge clk) begin
        rst_n_q <= rst_n;
        in_valid_q <= in_valid;
        in_ready <= in_ready_d;
        in_data_q <= in_data;
        out_valid <= out_valid_d;
        out_ready_q <= out_ready;
        out_data <= out_data_d;
    end
    gelu_unit u_dut (
        .clk,
        .rst_n(rst_n_q),
        .in_valid(in_valid_q),
        .in_ready(in_ready_d),
        .in_data(in_data_q),
        .out_valid(out_valid_d),
        .out_ready(out_ready_q),
        .out_data(out_data_d)
    );
endmodule
