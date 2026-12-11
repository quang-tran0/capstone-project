`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL). Registers every input and output,
// so all paths are timed register to register.
module gemm_loader_ooc (
    input  logic clk, rst_n, start,
    input  logic [10:0] dim_k, input logic [3:0] dim_mt, input logic [6:0] dim_nt,
    input  logic [3:0] dim_batch,
    output logic busy, proto_err,
    input  logic [127:0] s_tdata, input logic s_tvalid, output logic s_tready, input logic s_tlast,
    output logic a_wr_en, output logic [13:0] a_wr_addr, output logic [127:0] a_wr_data,
    input  logic b_bank_ready, output logic b_wr_en, output logic [10:0] b_wr_addr,
    output logic [127:0] b_wr_data, output logic b_commit,
    output logic a_ready, input logic a_release,
    input  logic [2:0] row_sel, output logic [19:0] row_m_row [16],
    output logic signed [6:0] row_s_row [16]
);
    logic rst_q, start_q, tvalid_q, tlast_q, bank_q, rel_q;
    logic [10:0] k_q; logic [3:0] mt_q, b_q; logic [6:0] nt_q; logic [127:0] d_q; logic [2:0] sel_q;
    logic busy_d, perr_d, tready_d, aw_d, bw_d, bc_d, ar_d;
    logic [13:0] aa_d; logic [10:0] ba_d; logic [127:0] ad_d, bd_d;
    logic [19:0] m_d [16]; logic signed [6:0] s_d [16];
    always_ff @(posedge clk) begin
        {rst_q, start_q, tvalid_q, tlast_q, bank_q, rel_q, k_q, mt_q, nt_q, b_q, d_q, sel_q} <=
            {rst_n, start, s_tvalid, s_tlast, b_bank_ready, a_release, dim_k, dim_mt, dim_nt,
             dim_batch, s_tdata, row_sel};
        {busy, proto_err, s_tready, a_wr_en, b_wr_en, b_commit, a_ready, a_wr_addr, b_wr_addr,
         a_wr_data, b_wr_data} <= {busy_d, perr_d, tready_d, aw_d, bw_d, bc_d, ar_d, aa_d, ba_d,
                                   ad_d, bd_d};
        for (int i = 0; i < 16; i++) begin row_m_row[i] <= m_d[i]; row_s_row[i] <= s_d[i]; end
    end
    gemm_loader u_ld (
        .clk, .rst_n(rst_q), .start(start_q), .dim_k(k_q), .dim_mt(mt_q), .dim_nt(nt_q),
        .dim_batch(b_q), .busy(busy_d), .proto_err(perr_d),
        .s_tdata(d_q), .s_tvalid(tvalid_q), .s_tready(tready_d), .s_tlast(tlast_q),
        .a_wr_en(aw_d), .a_wr_addr(aa_d), .a_wr_data(ad_d),
        .b_bank_ready(bank_q), .b_wr_en(bw_d), .b_wr_addr(ba_d), .b_wr_data(bd_d), .b_commit(bc_d),
        .a_ready(ar_d), .a_release(rel_q), .row_sel(sel_q), .row_m_row(m_d), .row_s_row(s_d));
endmodule
