`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL). Registers every input and output,
// so all paths are timed register to register.
module out_packer_ooc (
    input  logic clk, rst_n, start,
    input  logic [3:0] dim_mt, input logic [6:0] dim_nt, input logic [3:0] dim_batch,
    output logic busy, done, overflow,
    input  logic in_valid, output logic in_ready, input logic signed [31:0] in_data [16],
    input  logic [15:0] in_overflow, input logic in_last,
    output logic [127:0] m_tdata, output logic m_tvalid, input logic m_tready, output logic m_tlast
);
    logic rst_q, start_q, v_q, last_q, rdy_q;
    logic [3:0] mt_q, b_q; logic [6:0] nt_q; logic signed [31:0] d_q [16]; logic [15:0] o_q;
    logic busy_d, done_d, ovf_d, ir_d, tv_d, tl_d; logic [127:0] td_d;
    always_ff @(posedge clk) begin
        {rst_q, start_q, v_q, last_q, rdy_q, mt_q, nt_q, b_q, o_q} <=
            {rst_n, start, in_valid, in_last, m_tready, dim_mt, dim_nt, dim_batch, in_overflow};
        for (int j = 0; j < 16; j++) d_q[j] <= in_data[j];
        {busy, done, overflow, in_ready, m_tvalid, m_tlast, m_tdata} <=
            {busy_d, done_d, ovf_d, ir_d, tv_d, tl_d, td_d};
    end
    out_packer u_op (
        .clk, .rst_n(rst_q), .start(start_q), .dim_mt(mt_q), .dim_nt(nt_q), .dim_batch(b_q),
        .busy(busy_d), .done(done_d), .overflow(ovf_d),
        .in_valid(v_q), .in_ready(ir_d), .in_data(d_q), .in_overflow(o_q), .in_last(last_q),
        .m_tdata(td_d), .m_tvalid(tv_d), .m_tready(rdy_q), .m_tlast(tl_d));
endmodule
