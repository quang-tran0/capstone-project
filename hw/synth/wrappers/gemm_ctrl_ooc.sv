`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL). Registers every input and output,
// so all paths are timed register to register.
module gemm_ctrl_ooc (
    input  logic clk, rst_n, start,
    input  logic [10:0] dim_k, input logic [3:0] dim_mt, input logic [6:0] dim_nt,
    input  logic [3:0] dim_batch,
    output logic busy, done, input logic out_done,
    input  logic a_ready, output logic a_release, output logic [2:0] row_sel,
    input  logic [19:0] row_m_row [16], input logic signed [6:0] row_s_row [16],
    output logic rd_req_valid, input logic a_rd_req_ready, b_rd_req_ready,
    output logic [13:0] a_rd_addr, output logic [10:0] b_rd_addr, output logic rd_tag_hdr,
    input  logic b_rd_valid, input logic [127:0] b_rd_data, input logic b_rd_tag_hdr,
    output logic rd_ready,
    input  logic b_tile_valid, output logic b_release,
    output logic cmd_valid, input logic cmd_ready, output logic [10:0] cmd_k,
    output logic [19:0] cmd_m_row [16], output logic signed [6:0] cmd_s_row [16],
    output logic [6:0] cmd_m_col [16], output logic [4:0] cmd_n_col [16],
    output logic signed [31:0] cmd_bias [16],
    output logic in_valid, input logic in_ready
);
    logic rst_q, start_q, od_q, ar_q, arr_q, brr_q, bv_q, bt_q, tv_q, cr_q, ir_q;
    logic [10:0] k_q; logic [3:0] mt_q, b_q; logic [6:0] nt_q; logic [127:0] bd_q;
    logic [19:0] m_q [16]; logic signed [6:0] s_q [16];
    logic busy_d, done_d, rel_d, rv_d, th_d, rr_d, brel_d, cv_d, iv_d;
    logic [2:0] sel_d; logic [13:0] aa_d; logic [10:0] ba_d, ck_d;
    logic [19:0] cm_d [16]; logic signed [6:0] cs_d [16]; logic [6:0] mc_d [16];
    logic [4:0] nc_d [16]; logic signed [31:0] bi_d [16];
    always_ff @(posedge clk) begin
        {rst_q, start_q, od_q, ar_q, arr_q, brr_q, bv_q, bt_q, tv_q, cr_q, ir_q, k_q, mt_q, nt_q, b_q, bd_q} <=
            {rst_n, start, out_done, a_ready, a_rd_req_ready, b_rd_req_ready, b_rd_valid, b_rd_tag_hdr,
             b_tile_valid, cmd_ready, in_ready, dim_k, dim_mt, dim_nt, dim_batch, b_rd_data};
        {busy, done, a_release, rd_req_valid, rd_tag_hdr, rd_ready, b_release, cmd_valid, in_valid,
         row_sel, a_rd_addr, b_rd_addr, cmd_k} <=
            {busy_d, done_d, rel_d, rv_d, th_d, rr_d, brel_d, cv_d, iv_d, sel_d, aa_d, ba_d, ck_d};
        for (int i = 0; i < 16; i++) begin
            m_q[i] <= row_m_row[i]; s_q[i] <= row_s_row[i];
            cmd_m_row[i] <= cm_d[i]; cmd_s_row[i] <= cs_d[i]; cmd_m_col[i] <= mc_d[i];
            cmd_n_col[i] <= nc_d[i]; cmd_bias[i] <= bi_d[i];
        end
    end
    gemm_ctrl u_gc (
        .clk, .rst_n(rst_q), .start(start_q), .dim_k(k_q), .dim_mt(mt_q), .dim_nt(nt_q),
        .dim_batch(b_q), .busy(busy_d), .done(done_d), .out_done(od_q),
        .a_ready(ar_q), .a_release(rel_d), .row_sel(sel_d), .row_m_row(m_q), .row_s_row(s_q),
        .rd_req_valid(rv_d), .a_rd_req_ready(arr_q), .b_rd_req_ready(brr_q),
        .a_rd_addr(aa_d), .b_rd_addr(ba_d), .rd_tag_hdr(th_d),
        .b_rd_valid(bv_q), .b_rd_data(bd_q), .b_rd_tag_hdr(bt_q), .rd_ready(rr_d),
        .b_tile_valid(tv_q), .b_release(brel_d),
        .cmd_valid(cv_d), .cmd_ready(cr_q), .cmd_k(ck_d), .cmd_m_row(cm_d), .cmd_s_row(cs_d),
        .cmd_m_col(mc_d), .cmd_n_col(nc_d), .cmd_bias(bi_d), .in_valid(iv_d), .in_ready(ir_q));
endmodule
