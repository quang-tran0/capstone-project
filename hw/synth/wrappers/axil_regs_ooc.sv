`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL). Registers every input and output,
// so all paths are timed register to register.
module axil_regs_ooc (
    input  logic clk, rst_n,
    input  logic [5:0] awaddr, input logic awvalid, output logic awready,
    input  logic [31:0] wdata, input logic [3:0] wstrb, input logic wvalid, output logic wready,
    output logic [1:0] bresp, output logic bvalid, input logic bready,
    input  logic [5:0] araddr, input logic arvalid, output logic arready,
    output logic [31:0] rdata, output logic [1:0] rresp, output logic rvalid, input logic rready,
    output logic start, soft_reset, output logic [10:0] dim_k, output logic [3:0] dim_mt,
    output logic [6:0] dim_nt, output logic [3:0] dim_batch,
    input  logic busy, done, overflow, proto_err, output logic irq
);
    logic rst_q, awv_q, wv_q, br_q, arv_q, rr_q, busy_q, done_q, ovf_q, perr_q;
    logic [5:0] awa_q, ara_q; logic [31:0] wd_q; logic [3:0] ws_q;
    logic awr_d, wr_d, bv_d, arr_d, rv_d, st_d, sr_d, irq_d; logic [1:0] br_d, rr_d;
    logic [31:0] rd_d; logic [10:0] k_d; logic [3:0] mt_d, b_d; logic [6:0] nt_d;
    always_ff @(posedge clk) begin
        {rst_q, awv_q, wv_q, br_q, arv_q, rr_q, busy_q, done_q, ovf_q, perr_q, awa_q, ara_q, wd_q, ws_q} <=
            {rst_n, awvalid, wvalid, bready, arvalid, rready, busy, done, overflow, proto_err,
             awaddr, araddr, wdata, wstrb};
        {awready, wready, bvalid, arready, rvalid, start, soft_reset, irq, bresp, rresp, rdata,
         dim_k, dim_mt, dim_nt, dim_batch} <=
            {awr_d, wr_d, bv_d, arr_d, rv_d, st_d, sr_d, irq_d, br_d, rr_d, rd_d, k_d, mt_d, nt_d, b_d};
    end
    axil_regs u_ax (
        .clk, .rst_n(rst_q),
        .s_axil_awaddr(awa_q), .s_axil_awvalid(awv_q), .s_axil_awready(awr_d),
        .s_axil_wdata(wd_q), .s_axil_wstrb(ws_q), .s_axil_wvalid(wv_q), .s_axil_wready(wr_d),
        .s_axil_bresp(br_d), .s_axil_bvalid(bv_d), .s_axil_bready(br_q),
        .s_axil_araddr(ara_q), .s_axil_arvalid(arv_q), .s_axil_arready(arr_d),
        .s_axil_rdata(rd_d), .s_axil_rresp(rr_d), .s_axil_rvalid(rv_d), .s_axil_rready(rr_q),
        .start(st_d), .soft_reset(sr_d), .dim_k(k_d), .dim_mt(mt_d), .dim_nt(nt_d),
        .dim_batch(b_d), .busy(busy_q), .done(done_q), .overflow(ovf_q), .proto_err(perr_q),
        .irq(irq_d));
endmodule
