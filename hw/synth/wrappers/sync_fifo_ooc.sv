`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL). Output FIFO configuration
// (128 x 64, LUTRAM). Registers every input, as the row writer and the
// AXI4-Stream ready will be, and every output, so the asynchronous LUTRAM
// read and the flag compares are timed register to register.
module sync_fifo_ooc #(
    parameter int DATA_WIDTH = 128,
    parameter int DEPTH      = 64,
    localparam int LEVEL_WIDTH = (DEPTH > 1) ? $clog2(DEPTH + 1) : 1
) (
    input  logic                   clk,
    input  logic                   rst_n,
    input  logic                   wr_en,
    input  logic [DATA_WIDTH-1:0]  wr_data,
    input  logic                   rd_en,
    output logic [DATA_WIDTH-1:0]  rd_data,
    output logic                   full,
    output logic                   empty,
    output logic [LEVEL_WIDTH-1:0] level
);
    logic                   rst_n_q, wr_en_q, rd_en_q;
    logic [DATA_WIDTH-1:0]  wr_data_q;
    wire  [DATA_WIDTH-1:0]  fifo_rd_data;
    wire                    fifo_full, fifo_empty;
    wire  [LEVEL_WIDTH-1:0] fifo_level;

    always_ff @(posedge clk) begin
        rst_n_q   <= rst_n;
        wr_en_q   <= wr_en;
        rd_en_q   <= rd_en;
        wr_data_q <= wr_data;
        rd_data   <= fifo_rd_data;
        full      <= fifo_full;
        empty     <= fifo_empty;
        level     <= fifo_level;
    end

    sync_fifo #(
        .DATA_WIDTH(DATA_WIDTH), .DEPTH(DEPTH)
    ) u_fifo (
        .clk(clk), .rst_n(rst_n_q),
        .wr_en(wr_en_q), .wr_data(wr_data_q), .rd_en(rd_en_q),
        .rd_data(fifo_rd_data), .full(fifo_full), .empty(fifo_empty), .level(fifo_level)
    );
endmodule
