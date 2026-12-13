`timescale 1ns/1ps

// Operator engine: runs one operator job on rows streamed over AXI4-Stream (spec, chapter
// Operator Engine). The operator is chosen by OP:
//
//   1 QUANT      row of len Q.16 -> ceil(len/16) code beats + trailer {m, n}      quant_unit
//   2 LAYERNORM  G, B, then rows of len int32 -> rows of len Q.16                 layernorm_unit
//   3 SOFTMAX    row of len Q.16 -> ceil(len/16) code beats + trailer {E, m, n}   softmax_unit
//   4 GELU       row of len Q.16 -> row of len Q.16                               gelu_unit
//
// Input stream: (LAYERNORM only) ceil(len/4) beats of G then ceil(len/4) beats of B, then
// `rows` rows of ceil(len/4) beats; four int32 lanes per beat, lane l of beat b is element
// 4b + l, padding lanes ignored. s_tlast is expected on the last beat of the job; a
// mismatch raises proto_err (held until the next start) and the job goes on by count.
// Output stream: `rows` rows in order, m_tlast on the last beat of the job; done is pulsed
// when that beat is taken. overflow pulses with each overflowing row (quantize peak too
// large, LayerNorm output beyond 32 bits).
//
// Spec: docs/hw/op_engine.md (OE1-OE7).
module op_engine #(
    parameter int QU_LEN_MAX = 1536,
    parameter int SM_LEN_MAX = 1536,
    parameter int LN_LEN_MAX = 384
) (
    input  logic         clk,
    input  logic         rst_n,

    input  logic         start,         // one cycle, with op, len, rows valid
    input  logic [2:0]   op,
    input  logic [10:0]  len,
    input  logic [15:0]  rows,
    output logic         busy,
    output logic         done,          // one cycle
    output logic         overflow,      // one cycle
    output logic         proto_err,     // level, until the next start

    input  logic [127:0] s_tdata,
    input  logic         s_tvalid,
    output logic         s_tready,
    input  logic         s_tlast,

    output logic [127:0] m_tdata,
    output logic         m_tvalid,
    input  logic         m_tready,
    output logic         m_tlast
);
    localparam logic [2:0] OP_QUANT = 3'd1, OP_LN = 3'd2, OP_SOFTMAX = 3'd3, OP_GELU = 3'd4;
    localparam int LN_AW = ((LN_LEN_MAX + 3) / 4 > 1) ? $clog2((LN_LEN_MAX + 3) / 4) : 1;

    // ---------------- job ----------------
    logic [2:0]  op_q;
    logic [10:0] len_q;
    logic [15:0] rows_q;
    logic [8:0]  in_last_beat, out_last_beat;
    logic        has_trailer;

    assign has_trailer   = (op_q == OP_QUANT) || (op_q == OP_SOFTMAX);
    assign in_last_beat  = 9'((len_q + 11'd3) >> 2) - 1'b1;
    assign out_last_beat = has_trailer ? 9'((len_q + 11'd15) >> 4) : in_last_beat;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            op_q   <= '0;
            len_q  <= 11'd1;
            rows_q <= 16'd1;
        end
        else if (start && !busy) begin
            op_q   <= op;
            len_q  <= len;
            rows_q <= rows;
        end
    end

    // unit handshakes
    logic         qu_in_ready, ln_in_ready, sm_in_ready, ge_in_ready;
    logic         qu_out_valid, ln_out_valid, sm_out_valid, ge_out_valid;
    logic [127:0] qu_out_data, ln_out_data, sm_out_data, ge_out_data;
    logic         qu_ovf, ln_ovf, out_take;

    // ---------------- input side ----------------
    typedef enum logic [1:0] {I_IDLE, I_PARAM, I_ROWS} in_state_t;
    in_state_t   in_state;
    logic        psel;                  // parameter block: 0 = G, 1 = B
    logic [8:0]  ib;
    logic [15:0] ir;
    logic        unit_in_ready, accept, exp_last;

    always_comb begin
        case (op_q)
            OP_QUANT:   unit_in_ready = qu_in_ready;
            OP_LN:      unit_in_ready = ln_in_ready;
            OP_SOFTMAX: unit_in_ready = sm_in_ready;
            OP_GELU:    unit_in_ready = ge_in_ready;
            default:    unit_in_ready = 1'b0;
        endcase
    end

    assign s_tready = (in_state == I_PARAM) || (in_state == I_ROWS && unit_in_ready);
    assign accept   = s_tvalid && s_tready;
    assign exp_last = (in_state == I_ROWS) && (ib == in_last_beat) && (ir == rows_q - 1'b1);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            in_state  <= I_IDLE;
            psel      <= 1'b0;
            ib        <= '0;
            ir        <= '0;
            proto_err <= 1'b0;
        end
        else if (start && !busy) begin
            if (op == OP_LN) in_state <= I_PARAM;
            else             in_state <= I_ROWS;
            psel      <= 1'b0;
            ib        <= '0;
            ir        <= '0;
            proto_err <= 1'b0;
        end
        else if (accept) begin
            if (s_tlast != exp_last) proto_err <= 1'b1;
            ib <= (ib == in_last_beat) ? '0 : ib + 1'b1;
            if (ib == in_last_beat) begin
                if (in_state == I_PARAM) begin
                    psel <= 1'b1;
                    if (psel) in_state <= I_ROWS;
                end
                else begin
                    ir <= ir + 1'b1;
                    if (ir == rows_q - 1'b1) in_state <= I_IDLE;
                end
            end
        end
    end

    // ---------------- units ----------------
    logic         row_valid;
    assign row_valid = s_tvalid && (in_state == I_ROWS);


    quant_unit #(.LEN_MAX(QU_LEN_MAX)) u_quant (
        .clk, .rst_n, .len(len_q),
        .in_valid(row_valid && op_q == OP_QUANT), .in_ready(qu_in_ready), .in_data(s_tdata),
        .out_valid(qu_out_valid), .out_ready(out_take && op_q == OP_QUANT),
        .out_data(qu_out_data), .overflow(qu_ovf)
    );

    layernorm_unit #(.LEN_MAX(LN_LEN_MAX)) u_layernorm (
        .clk, .rst_n, .len(len_q),
        .par_wr_en(accept && in_state == I_PARAM), .par_wr_sel(psel),
        .par_wr_addr(ib[LN_AW-1:0]), .par_wr_data(s_tdata),
        .in_valid(row_valid && op_q == OP_LN), .in_ready(ln_in_ready), .in_data(s_tdata),
        .out_valid(ln_out_valid), .out_ready(out_take && op_q == OP_LN),
        .out_data(ln_out_data), .overflow(ln_ovf)
    );

    softmax_unit #(.LEN_MAX(SM_LEN_MAX)) u_softmax (
        .clk, .rst_n, .len(len_q),
        .in_valid(row_valid && op_q == OP_SOFTMAX), .in_ready(sm_in_ready), .in_data(s_tdata),
        .out_valid(sm_out_valid), .out_ready(out_take && op_q == OP_SOFTMAX),
        .out_data(sm_out_data)
    );

    gelu_unit u_gelu (
        .clk, .rst_n,
        .in_valid(row_valid && op_q == OP_GELU), .in_ready(ge_in_ready), .in_data(s_tdata),
        .out_valid(ge_out_valid), .out_ready(out_take && op_q == OP_GELU),
        .out_data(ge_out_data)
    );

    // ---------------- output side ----------------
    logic        unit_out_valid;
    logic [8:0]  ob;
    logic [15:0] orow;
    logic        out_last;

    always_comb begin
        case (op_q)
            OP_QUANT:   {unit_out_valid, m_tdata} = {qu_out_valid, qu_out_data};
            OP_LN:      {unit_out_valid, m_tdata} = {ln_out_valid, ln_out_data};
            OP_SOFTMAX: {unit_out_valid, m_tdata} = {sm_out_valid, sm_out_data};
            OP_GELU:    {unit_out_valid, m_tdata} = {ge_out_valid, ge_out_data};
            default:    {unit_out_valid, m_tdata} = {1'b0, 128'd0};
        endcase
    end

    assign out_last = (ob == out_last_beat) && (orow == rows_q - 1'b1);
    assign m_tvalid = busy && unit_out_valid;
    assign m_tlast  = out_last;
    assign out_take = busy && m_tready;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            busy     <= 1'b0;
            done     <= 1'b0;
            overflow <= 1'b0;
            ob       <= '0;
            orow     <= '0;
        end
        else begin
            done     <= 1'b0;
            overflow <= qu_ovf || ln_ovf;
            if (start && !busy) begin
                busy <= (op == OP_QUANT) || (op == OP_LN) || (op == OP_SOFTMAX)
                        || (op == OP_GELU);
                ob   <= '0;
                orow <= '0;
            end
            else if (m_tvalid && m_tready) begin
                ob <= (ob == out_last_beat) ? '0 : ob + 1'b1;
                if (ob == out_last_beat) orow <= orow + 1'b1;
                if (out_last) begin
                    busy <= 1'b0;
                    done <= 1'b1;
                end
            end
        end
    end
endmodule
