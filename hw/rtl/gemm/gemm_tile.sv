`timescale 1ns/1ps

// One output tile of the GEMM job (spec Eq. 3.1): N x N results C[i][j] in Q.16 from
// K beats of A (column k of an A row tile) and K beats of B (row k of a B column tile).
//
//   command : cmd_k and the row / column fields of the tile, one handshake per tile
//   operands: one A beat and one B beat per step (in_valid / in_ready)
//   results : one row of N Q.16 values per cycle (out_valid / out_ready)
//
// A small tile sequencer runs   CLEAR -> STREAM (K steps) -> FLUSH (2(N-1) steps)
// -> DRAIN (array_drain, N rows) and then takes the next command. The array is
// stalled while it drains; the rows then flow through N rescale_units while the
// next tile already streams.
//
// The operand beats are registered before the skew buffers, so lane 0 of each
// skew buffer, which is a wire, is fed from a flip-flop, and step_en comes from a
// register (replicated by max_fanout for the N x N PEs, open issue I02).
//
// The fields are kept in two copies: the command copy, taken with the command,
// and the drain copy, taken from it when the drain starts. The drain of a tile
// starts only when the drain output register is empty, so no row still waiting
// for its rescale sees the fields of the next tile.
//
// Spec: docs/hw/gemm_tile.md (GT1-GT8).
module gemm_tile #(
    parameter int N     = 16,
    parameter int K_MAX = 1536,
    localparam int K_W   = $clog2(K_MAX + 1),
    localparam int ROW_W = (N > 1) ? $clog2(N) : 1
) (
    input  logic               clk,
    input  logic               rst_n,

    // tile command
    input  logic               cmd_valid,
    output logic               cmd_ready,
    input  logic [K_W-1:0]     cmd_k,
    input  wire         [19:0] cmd_m_row [N],
    input  wire  signed [6:0]  cmd_s_row [N],
    input  wire         [6:0]  cmd_m_col [N],
    input  wire         [4:0]  cmd_n_col [N],
    input  wire  signed [31:0] cmd_bias  [N],

    // operand beats
    input  logic               in_valid,
    output logic               in_ready,
    input  wire  signed [7:0]  in_a [N],
    input  wire  signed [7:0]  in_b [N],

    // result rows
    output logic               out_valid,
    input  logic               out_ready,
    output logic signed [31:0] out_data [N],
    output logic [N-1:0]       out_overflow,
    output logic [ROW_W-1:0]   out_row,
    output logic               out_last,

    output logic               busy          // a tile is in the array or being drained
);
    localparam int FLUSH = 2 * (N - 1);
    localparam int FL_W  = $clog2(FLUSH + 2);

    // ---------------- sequencer ----------------
    typedef enum logic [2:0] {IDLE, CLEAR, STREAM, FLUSHING, DRAIN_WAIT, DRAINING} state_t;
    state_t state;
    logic [K_W-1:0]  k_left;
    logic [FL_W-1:0] flush_left;

    // command copy of the fields
    logic        [19:0] c_m_row [N];
    logic signed [6:0]  c_s_row [N];
    logic        [6:0]  c_m_col [N];
    logic        [4:0]  c_n_col [N];
    logic signed [31:0] c_bias  [N];
    // drain copy, used by the rescale units
    logic        [19:0] d_m_row [N];
    logic signed [6:0]  d_s_row [N];
    logic        [6:0]  d_m_col [N];
    logic        [4:0]  d_n_col [N];
    logic signed [31:0] d_bias  [N];

    logic beat_take;                          // operand handshake this cycle
    logic cmd_take;                           // command handshake this cycle
    logic drain_start, drain_busy, drain_out_valid;

    // The next command is taken as soon as the drain has read the array.
    assign cmd_ready  = (state == IDLE) || (state == DRAINING && !drain_busy);
    assign cmd_take   = cmd_valid && cmd_ready;
    assign in_ready   = (state == STREAM);
    assign beat_take  = in_valid && in_ready;
    assign drain_start = (state == DRAIN_WAIT) && !drain_busy && !drain_out_valid;
    assign busy       = (state != IDLE);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state      <= IDLE;
            k_left     <= '0;
            flush_left <= '0;
        end
        else begin
            case (state)
                IDLE: if (cmd_take) begin
                    k_left <= cmd_k;
                    state  <= CLEAR;
                end
                CLEAR: begin
                    flush_left <= FL_W'(FLUSH);
                    if (k_left == 0) begin
                        state <= FLUSHING;
                    end else begin
                        state <= STREAM;
                    end
                end
                STREAM: if (beat_take) begin
                    k_left <= k_left - 1'b1;
                    if (k_left == 1) begin
                        state <= FLUSHING;
                    end
                end
                FLUSHING: begin
                    flush_left <= flush_left - 1'b1;
                    if (flush_left == 1 || FLUSH == 0) begin
                        state <= DRAIN_WAIT;
                    end
                end
                DRAIN_WAIT: if (drain_start) begin
                    state <= DRAINING;
                end
                DRAINING: if (!drain_busy) begin
                    k_left <= cmd_k;
                    if (cmd_take) begin
                        state <= CLEAR;
                    end else begin
                        state <= IDLE;
                    end
                end
                default:    state <= IDLE;
            endcase
        end
    end

    always_ff @(posedge clk) begin
        for (int i = 0; i < N; i++) begin
            if (cmd_take) begin
                c_m_row[i] <= cmd_m_row[i]; c_s_row[i] <= cmd_s_row[i];
                c_m_col[i] <= cmd_m_col[i]; c_n_col[i] <= cmd_n_col[i]; c_bias[i] <= cmd_bias[i];
            end
            if (drain_start) begin
                d_m_row[i] <= c_m_row[i]; d_s_row[i] <= c_s_row[i];
                d_m_col[i] <= c_m_col[i]; d_n_col[i] <= c_n_col[i]; d_bias[i] <= c_bias[i];
            end
        end
    end

    // ---------------- registered array control and operands ----------------
    // step_q: one array step this cycle (a beat, or a flush step).
    (* max_fanout = 32 *) logic step_q;
    (* max_fanout = 32 *) logic clear_q;
    logic              beat_valid_q;
    logic signed [7:0] a_q [N];
    logic signed [7:0] b_q [N];

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            step_q       <= 1'b0;
            clear_q      <= 1'b0;
            beat_valid_q <= 1'b0;
        end
        else begin
            step_q       <= beat_take || (state == FLUSHING);
            clear_q      <= (state == CLEAR);
            beat_valid_q <= beat_take;
        end
    end
    // Hold the last beat during stalls (lane 0 of the skew is a wire).
    always_ff @(posedge clk) begin
        if (beat_take) begin
            for (int i = 0; i < N; i++) begin
                a_q[i] <= in_a[i];
                b_q[i] <= in_b[i];
            end
        end
    end

    // ---------------- skew buffers ----------------
    wire [7:0]   a_beat [N], b_beat [N];      // skew ports are unsigned
    wire [7:0]   a_skew [N], b_skew [N];
    wire [N-1:0] a_skew_valid, b_skew_valid;
    for (genvar i = 0; i < N; i++) begin : beat
        assign a_beat[i] = a_q[i];
        assign b_beat[i] = b_q[i];
    end

    skew_buffer #(.LANES(N), .WIDTH(8)) u_skew_a (
        .clk(clk), .rst_n(rst_n), .step_en(step_q),
        .in_data(a_beat), .in_valid({N{beat_valid_q}}),
        .out_data(a_skew), .out_valid(a_skew_valid)
    );
    skew_buffer #(.LANES(N), .WIDTH(8)) u_skew_b (
        .clk(clk), .rst_n(rst_n), .step_en(step_q),
        .in_data(b_beat), .in_valid({N{beat_valid_q}}),
        .out_data(b_skew), .out_valid(b_skew_valid)
    );

    // ---------------- systolic array ----------------
    wire signed [7:0]  a_arr [N], b_arr [N];
    wire signed [31:0] acc [N][N];
    for (genvar i = 0; i < N; i++) begin : arr_in
        assign a_arr[i] = a_skew[i];
        assign b_arr[i] = b_skew[i];
    end

    systolic_array #(.ROWS(N), .COLS(N), .A_WIDTH(8), .B_WIDTH(8), .ACC_WIDTH(32)) u_array (
        .clk(clk), .rst_n(rst_n), .step_en(step_q), .acc_clear(clear_q),
        .a_in(a_arr), .b_in(b_arr), .a_valid_in(a_skew_valid), .b_valid_in(b_skew_valid),
        .acc_out(acc)
    );

    // ---------------- drain ----------------
    logic signed [31:0] dr_data [N];
    logic [ROW_W-1:0]   dr_row;
    logic               dr_last, dr_ready;

    array_drain #(.ROWS(N), .COLS(N), .ACC_WIDTH(32)) u_drain (
        .clk(clk), .rst_n(rst_n), .start(drain_start), .busy(drain_busy), .acc_in(acc),
        .out_valid(drain_out_valid), .out_ready(dr_ready),
        .out_data(dr_data), .out_row(dr_row), .out_last(dr_last)
    );

    // ---------------- rescale units, one per column, in lockstep ----------------
    logic [N-1:0] rs_in_ready, rs_out_valid;
    logic [ROW_W:0] rs_tag [N];
    assign dr_ready  = rs_in_ready[0];
    assign out_valid = rs_out_valid[0];
    assign out_row   = rs_tag[0][ROW_W:1];
    assign out_last  = rs_tag[0][0];

    for (genvar c = 0; c < N; c++) begin : rescale
        rescale_unit #(.TAG_WIDTH(ROW_W + 1)) u_rescale (
            .clk(clk), .rst_n(rst_n),
            .in_valid(drain_out_valid), .in_ready(rs_in_ready[c]),
            .acc(dr_data[c]),
            .m_row(d_m_row[dr_row]), .s_row(d_s_row[dr_row]),
            .m_col(d_m_col[c]), .n_col(d_n_col[c]), .bias(d_bias[c]),
            .in_tag({dr_row, dr_last}),
            .out_valid(rs_out_valid[c]), .out_ready(out_ready),
            .out_data(out_data[c]), .out_overflow(out_overflow[c]), .out_tag(rs_tag[c])
        );
    end
endmodule
