`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL). Registers every input, as the
// PE accumulators (acc_in) and gemm_ctrl / rescale units (start, out_ready)
// will in gemm_tile, and every output, so all paths are timed register to
// register.
module array_drain_ooc #(
    parameter int ROWS      = 16,
    parameter int COLS      = 16,
    parameter int ACC_WIDTH = 32,
    localparam int ROW_W    = (ROWS > 1) ? $clog2(ROWS) : 1
) (
    input  logic                        clk,
    input  logic                        rst_n,
    input  logic                        start,
    output logic                        busy,
    input  wire  signed [ACC_WIDTH-1:0] acc_in [ROWS][COLS],
    output logic                        out_valid,
    input  logic                        out_ready,
    output logic signed [ACC_WIDTH-1:0] out_data [COLS],
    output logic [ROW_W-1:0]            out_row,
    output logic                        out_last
);
    logic                        rst_n_q, start_q, ready_q;
    logic signed [ACC_WIDTH-1:0] acc_q [ROWS][COLS];
    logic                        busy_d, valid_d, last_d;
    logic signed [ACC_WIDTH-1:0] data_d [COLS];
    logic [ROW_W-1:0]            row_d;

    always_ff @(posedge clk) begin
        rst_n_q   <= rst_n;
        start_q   <= start;
        ready_q   <= out_ready;
        acc_q     <= acc_in;
        busy      <= busy_d;
        out_valid <= valid_d;
        out_data  <= data_d;
        out_row   <= row_d;
        out_last  <= last_d;
    end

    array_drain #(
        .ROWS(ROWS), .COLS(COLS), .ACC_WIDTH(ACC_WIDTH)
    ) u_drain (
        .clk(clk), .rst_n(rst_n_q), .start(start_q), .busy(busy_d), .acc_in(acc_q),
        .out_valid(valid_d), .out_ready(ready_q),
        .out_data(data_d), .out_row(row_d), .out_last(last_d)
    );
endmodule
