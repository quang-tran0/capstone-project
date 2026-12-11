`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL). Registers every input, as the
// A Buffer / B Tile Buffer URAM output registers and the GEMM Controller will,
// and every output, as the Output FIFO will, so all paths are timed register to
// register.
module gemm_tile_ooc #(
    parameter int N     = 16,
    parameter int K_MAX = 1536,
    localparam int K_W   = $clog2(K_MAX + 1),
    localparam int ROW_W = (N > 1) ? $clog2(N) : 1
) (
    input  logic               clk,
    input  logic               rst_n,
    input  logic               cmd_valid,
    output logic               cmd_ready,
    input  logic [K_W-1:0]     cmd_k,
    input  wire         [19:0] cmd_m_row [N],
    input  wire  signed [6:0]  cmd_s_row [N],
    input  wire         [6:0]  cmd_m_col [N],
    input  wire         [4:0]  cmd_n_col [N],
    input  wire  signed [31:0] cmd_bias  [N],
    input  logic               in_valid,
    output logic               in_ready,
    input  wire  signed [7:0]  in_a [N],
    input  wire  signed [7:0]  in_b [N],
    output logic               out_valid,
    input  logic               out_ready,
    output logic signed [31:0] out_data [N],
    output logic [N-1:0]       out_overflow,
    output logic [ROW_W-1:0]   out_row,
    output logic               out_last,
    output logic               busy
);
    logic               rst_n_q, cmd_valid_q, in_valid_q, out_ready_q;
    logic [K_W-1:0]     cmd_k_q;
    logic        [19:0] m_row_q [N];
    logic signed [6:0]  s_row_q [N];
    logic        [6:0]  m_col_q [N];
    logic        [4:0]  n_col_q [N];
    logic signed [31:0] bias_q  [N];
    logic signed [7:0]  a_q [N], b_q [N];
    logic               cmd_ready_d, in_ready_d, out_valid_d, out_last_d, busy_d;
    logic signed [31:0] data_d [N];
    logic [N-1:0]       ovf_d;
    logic [ROW_W-1:0]   row_d;

    always_ff @(posedge clk) begin
        {rst_n_q, cmd_valid_q, in_valid_q, out_ready_q, cmd_k_q} <=
            {rst_n, cmd_valid, in_valid, out_ready, cmd_k};
        for (int i = 0; i < N; i++) begin
            m_row_q[i] <= cmd_m_row[i]; s_row_q[i] <= cmd_s_row[i]; m_col_q[i] <= cmd_m_col[i];
            n_col_q[i] <= cmd_n_col[i]; bias_q[i]  <= cmd_bias[i];
            a_q[i] <= in_a[i]; b_q[i] <= in_b[i];
            out_data[i] <= data_d[i];
        end
        {cmd_ready, in_ready, out_valid, out_last, busy, out_overflow, out_row} <=
            {cmd_ready_d, in_ready_d, out_valid_d, out_last_d, busy_d, ovf_d, row_d};
    end

    gemm_tile #(.N(N), .K_MAX(K_MAX)) u_tile (
        .clk(clk), .rst_n(rst_n_q),
        .cmd_valid(cmd_valid_q), .cmd_ready(cmd_ready_d), .cmd_k(cmd_k_q),
        .cmd_m_row(m_row_q), .cmd_s_row(s_row_q), .cmd_m_col(m_col_q),
        .cmd_n_col(n_col_q), .cmd_bias(bias_q),
        .in_valid(in_valid_q), .in_ready(in_ready_d), .in_a(a_q), .in_b(b_q),
        .out_valid(out_valid_d), .out_ready(out_ready_q), .out_data(data_d),
        .out_overflow(ovf_d), .out_row(row_d), .out_last(out_last_d), .busy(busy_d)
    );
endmodule
