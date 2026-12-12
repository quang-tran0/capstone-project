`timescale 1ns/1ps

// Top level of the agent self-test (agent_selftest_pkg.sv). The test is chosen
// at run time with +UVM_TESTNAME=<test>.
module tb_agent_selftest;
    import uvm_pkg::*;
    import agent_selftest_pkg::*;

    localparam int FIFO_DEPTH = 4;

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    always #5 clk = ~clk;                 // 100 MHz is enough for a protocol test
    initial begin
        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
    end

    // ---------------- AXI4-Lite: agent -> RAM slave ----------------
    axil_if axil (.clk(clk), .rst_n(rst_n));

    axil_ram_slave #(.WORDS(RAM_WORDS)) u_ram (
        .clk(clk), .rst_n(rst_n),
        .awaddr(axil.awaddr), .awvalid(axil.awvalid), .awready(axil.awready),
        .wdata(axil.wdata), .wstrb(axil.wstrb), .wvalid(axil.wvalid), .wready(axil.wready),
        .bresp(axil.bresp), .bvalid(axil.bvalid), .bready(axil.bready),
        .araddr(axil.araddr), .arvalid(axil.arvalid), .arready(axil.arready),
        .rdata(axil.rdata), .rresp(axil.rresp), .rvalid(axil.rvalid), .rready(axil.rready)
    );

    // ---------------- AXI4-Stream: agent -> sync_fifo -> agent ----------------
    axis_if #(.DATA_W(AXIS_W)) s_axis (.clk(clk), .rst_n(rst_n));
    axis_if #(.DATA_W(AXIS_W)) m_axis (.clk(clk), .rst_n(rst_n));

    // sync_fifo shows its head word on rd_data, so it maps directly onto a stream:
    // TREADY = not full, TVALID = not empty, TLAST travels as an extra bit.
    wire                full, empty;
    wire [AXIS_W:0]     fifo_out;

    sync_fifo #(.DATA_WIDTH(AXIS_W + 1), .DEPTH(FIFO_DEPTH)) u_fifo (
        .clk(clk), .rst_n(rst_n),
        .wr_en(s_axis.tvalid && s_axis.tready), .wr_data({s_axis.tlast, s_axis.tdata}),
        .rd_en(m_axis.tvalid && m_axis.tready), .rd_data(fifo_out),
        .full(full), .empty(empty), .level()
    );

    assign s_axis.tready = !full;
    assign m_axis.tvalid = !empty;
    assign m_axis.tdata  = fifo_out[AXIS_W-1:0];
    assign m_axis.tlast  = fifo_out[AXIS_W];

    // ---------------- Protocol checkers (hw/sva/) ----------------
    axil_protocol_sva #(.ADDR_W(32)) u_axil_sva (
        .clk(clk), .rst_n(rst_n),
        .awaddr(axil.awaddr), .awvalid(axil.awvalid), .awready(axil.awready),
        .wdata(axil.wdata), .wstrb(axil.wstrb), .wvalid(axil.wvalid), .wready(axil.wready),
        .bresp(axil.bresp), .bvalid(axil.bvalid), .bready(axil.bready),
        .araddr(axil.araddr), .arvalid(axil.arvalid), .arready(axil.arready),
        .rdata(axil.rdata), .rresp(axil.rresp), .rvalid(axil.rvalid), .rready(axil.rready)
    );
    axis_protocol_sva #(.DATA_W(AXIS_W)) u_s_axis_sva (
        .clk(clk), .rst_n(rst_n), .tdata(s_axis.tdata), .tvalid(s_axis.tvalid),
        .tready(s_axis.tready), .tlast(s_axis.tlast)
    );
    axis_protocol_sva #(.DATA_W(AXIS_W)) u_m_axis_sva (
        .clk(clk), .rst_n(rst_n), .tdata(m_axis.tdata), .tvalid(m_axis.tvalid),
        .tready(m_axis.tready), .tlast(m_axis.tlast)
    );

    initial begin
        uvm_config_db#(virtual axil_if)::set(null, "uvm_test_top", "axil_vif", axil);
        uvm_config_db#(virtual axis_if #(AXIS_W))::set(null, "uvm_test_top", "axis_in_vif",
                                                       s_axis);
        uvm_config_db#(virtual axis_if #(AXIS_W))::set(null, "uvm_test_top", "axis_out_vif",
                                                       m_axis);
        run_test();
    end
endmodule
