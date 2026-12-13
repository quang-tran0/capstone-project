`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL) for the whole operator engine.
// Registers every input and every output, so all paths are timed register to register.
module op_engine_ooc (
    input  logic clk,
    input  logic rst_n,
    input  logic start,
    input  logic [2:0] op,
    input  logic [10:0] len,
    input  logic [15:0] rows,
    output logic busy,
    output logic done,
    output logic overflow,
    output logic proto_err,
    input  logic [127:0] s_tdata,
    input  logic s_tvalid,
    output logic s_tready,
    input  logic s_tlast,
    output logic [127:0] m_tdata,
    output logic m_tvalid,
    input  logic m_tready,
    output logic m_tlast
);
    logic rst_n_q;
    logic start_q;
    logic [2:0] op_q;
    logic [10:0] len_q;
    logic [15:0] rows_q;
    logic busy_d;
    logic done_d;
    logic overflow_d;
    logic proto_err_d;
    logic [127:0] s_tdata_q;
    logic s_tvalid_q;
    logic s_tready_d;
    logic s_tlast_q;
    logic [127:0] m_tdata_d;
    logic m_tvalid_d;
    logic m_tready_q;
    logic m_tlast_d;
    always_ff @(posedge clk) begin
        rst_n_q <= rst_n;
        start_q <= start;
        op_q <= op;
        len_q <= len;
        rows_q <= rows;
        busy <= busy_d;
        done <= done_d;
        overflow <= overflow_d;
        proto_err <= proto_err_d;
        s_tdata_q <= s_tdata;
        s_tvalid_q <= s_tvalid;
        s_tready <= s_tready_d;
        s_tlast_q <= s_tlast;
        m_tdata <= m_tdata_d;
        m_tvalid <= m_tvalid_d;
        m_tready_q <= m_tready;
        m_tlast <= m_tlast_d;
    end
    op_engine u_dut (
        .clk,
        .rst_n(rst_n_q),
        .start(start_q),
        .op(op_q),
        .len(len_q),
        .rows(rows_q),
        .busy(busy_d),
        .done(done_d),
        .overflow(overflow_d),
        .proto_err(proto_err_d),
        .s_tdata(s_tdata_q),
        .s_tvalid(s_tvalid_q),
        .s_tready(s_tready_d),
        .s_tlast(s_tlast_q),
        .m_tdata(m_tdata_d),
        .m_tvalid(m_tvalid_d),
        .m_tready(m_tready_q),
        .m_tlast(m_tlast_d)
    );
endmodule
