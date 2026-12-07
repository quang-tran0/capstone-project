`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL). Registers every input, as the
// URAM output register / loader will in gemm_tile, and every output, as the
// PE operand registers will, so lane 0 (a wire) and the delayed lanes are all
// timed register to register.
module skew_buffer_ooc #(
    parameter int LANES = 16,
    parameter int WIDTH = 8
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic             step_en,
    input  wire  [WIDTH-1:0] in_data  [LANES],
    input  logic [LANES-1:0] in_valid,
    output logic [WIDTH-1:0] out_data [LANES],
    output logic [LANES-1:0] out_valid
);
    logic             rst_n_q, step_en_q;
    logic [WIDTH-1:0] in_data_q [LANES];
    logic [LANES-1:0] in_valid_q;
    wire  [WIDTH-1:0] skew_data [LANES];
    wire  [LANES-1:0] skew_valid;

    always_ff @(posedge clk) begin
        rst_n_q    <= rst_n;
        step_en_q  <= step_en;
        in_data_q  <= in_data;
        in_valid_q <= in_valid;
        out_data   <= skew_data;
        out_valid  <= skew_valid;
    end

    skew_buffer #(
        .LANES(LANES), .WIDTH(WIDTH)
    ) u_skew (
        .clk(clk), .rst_n(rst_n_q), .step_en(step_en_q),
        .in_data(in_data_q), .in_valid(in_valid_q),
        .out_data(skew_data), .out_valid(skew_valid)
    );
endmodule
