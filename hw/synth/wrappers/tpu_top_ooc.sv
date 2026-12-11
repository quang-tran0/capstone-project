`timescale 1ns/1ps

// Synthesis-only wrapper (not part of the RTL). Registers every input and output of
// tpu_top, so all paths are timed register to register, as if the block design's
// SmartConnect and DMA registered their side of every interface.
module tpu_top_ooc (
    input  logic clk, rst_n,
    input  logic [5:0] awaddr, input logic awvalid, output logic awready,
    input  logic [31:0] wdata, input logic [3:0] wstrb, input logic wvalid, output logic wready,
    output logic [1:0] bresp, output logic bvalid, input logic bready,
    input  logic [5:0] araddr, input logic arvalid, output logic arready,
    output logic [31:0] rdata, output logic [1:0] rresp, output logic rvalid, input logic rready,
    input  logic [127:0] s_tdata, input logic s_tvalid, output logic s_tready, input logic s_tlast,
    output logic [127:0] m_tdata, output logic m_tvalid, input logic m_tready, output logic m_tlast,
    output logic irq
);
    logic rst_q, awv_q, wv_q, br_q, arv_q, rr_q, sv_q, sl_q, mr_q;
    logic [5:0] awa_q, ara_q; logic [31:0] wd_q; logic [3:0] ws_q; logic [127:0] sd_q;
    logic awr_d, wr_d, bv_d, arr_d, rv_d, str_d, mv_d, ml_d, irq_d; logic [1:0] br_d, rr_d;
    logic [31:0] rd_d; logic [127:0] md_d;
    always_ff @(posedge clk) begin
        {rst_q, awv_q, wv_q, br_q, arv_q, rr_q, sv_q, sl_q, mr_q, awa_q, ara_q, wd_q, ws_q, sd_q} <=
            {rst_n, awvalid, wvalid, bready, arvalid, rready, s_tvalid, s_tlast, m_tready,
             awaddr, araddr, wdata, wstrb, s_tdata};
        {awready, wready, bvalid, arready, rvalid, s_tready, m_tvalid, m_tlast, irq, bresp, rresp,
         rdata, m_tdata} <=
            {awr_d, wr_d, bv_d, arr_d, rv_d, str_d, mv_d, ml_d, irq_d, br_d, rr_d, rd_d, md_d};
    end
    tpu_top u_top (
        .clk, .rst_n(rst_q),
        .s_axil_awaddr(awa_q), .s_axil_awvalid(awv_q), .s_axil_awready(awr_d),
        .s_axil_wdata(wd_q), .s_axil_wstrb(ws_q), .s_axil_wvalid(wv_q), .s_axil_wready(wr_d),
        .s_axil_bresp(br_d), .s_axil_bvalid(bv_d), .s_axil_bready(br_q),
        .s_axil_araddr(ara_q), .s_axil_arvalid(arv_q), .s_axil_arready(arr_d),
        .s_axil_rdata(rd_d), .s_axil_rresp(rr_d), .s_axil_rvalid(rv_d), .s_axil_rready(rr_q),
        .s_axis_tdata(sd_q), .s_axis_tvalid(sv_q), .s_axis_tready(str_d), .s_axis_tlast(sl_q),
        .m_axis_tdata(md_d), .m_axis_tvalid(mv_d), .m_axis_tready(mr_q), .m_axis_tlast(ml_d),
        .irq(irq_d));
endmodule
