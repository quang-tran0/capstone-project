`timescale 1ns/1ps

// Binds the protocol checkers to every instance of the official blocks that
// have an AXI port, standalone or inside tpu_top. Elaborate this module as a
// second top level next to the testbench (hw/sim/Makefile does it), e.g.
//   vsim ... work.testbench work.sva_bind
//   xelab ... testbench sva_bind
//
// Master-side reset checks are off where the testbench owns the request
// signals: hw/tb/testbench.sv drives the same ax_* requests into axil_regs and
// tpu_top and keeps the block that is not under test in reset, so those
// requests may toggle while one of them is in reset.
module sva_bind;
    bind axil_regs axil_protocol_sva #(
        .ADDR_W(6), .CHECK_MASTER_RESET(1'b0), .CHECK_SLAVE_RESET(1'b1)
    ) u_axil_sva (
        .clk(clk), .rst_n(rst_n),
        .awaddr(s_axil_awaddr), .awvalid(s_axil_awvalid), .awready(s_axil_awready),
        .wdata(s_axil_wdata), .wstrb(s_axil_wstrb), .wvalid(s_axil_wvalid),
        .wready(s_axil_wready),
        .bresp(s_axil_bresp), .bvalid(s_axil_bvalid), .bready(s_axil_bready),
        .araddr(s_axil_araddr), .arvalid(s_axil_arvalid), .arready(s_axil_arready),
        .rdata(s_axil_rdata), .rresp(s_axil_rresp), .rvalid(s_axil_rvalid),
        .rready(s_axil_rready)
    );

    // Operand stream into the loader (driven by the testbench or the DMA).
    bind gemm_loader axis_protocol_sva #(.DATA_W(128), .CHECK_RESET(1'b0)) u_s_axis_sva (
        .clk(clk), .rst_n(rst_n),
        .tdata(s_tdata), .tvalid(s_tvalid), .tready(s_tready), .tlast(s_tlast)
    );

    // Result stream out of the packer (driven by the DUT).
    bind out_packer axis_protocol_sva #(.DATA_W(128), .CHECK_RESET(1'b1)) u_m_axis_sva (
        .clk(clk), .rst_n(rst_n),
        .tdata(m_tdata), .tvalid(m_tvalid), .tready(m_tready), .tlast(m_tlast)
    );
endmodule
