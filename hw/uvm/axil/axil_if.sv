`timescale 1ns/1ps

// AXI4-Lite bus, 32-bit address and data. A DUT with a narrower address
// (tpu_top: 6 bits) is connected to the low bits in tb_top.
//
// mst_cb: what a master drives and samples. mon_cb: every signal, sampled only.
// Inputs are sampled just before the clock edge, outputs change 1 ns after it.
// SystemVerilog does not allow a module inside an interface, so tb_top instantiates
// hw/sva/axil_protocol_sva next to each instance of this interface.
interface axil_if (input logic clk, input logic rst_n);
    logic [31:0] awaddr;
    logic        awvalid, awready;
    logic [31:0] wdata;
    logic [3:0]  wstrb;
    logic        wvalid, wready;
    logic [1:0]  bresp;
    logic        bvalid, bready;
    logic [31:0] araddr;
    logic        arvalid, arready;
    logic [31:0] rdata;
    logic [1:0]  rresp;
    logic        rvalid, rready;

    clocking mst_cb @(posedge clk);
        default input #1step output #1;
        output awaddr, awvalid, wdata, wstrb, wvalid, bready, araddr, arvalid, rready;
        input  awready, wready, bresp, bvalid, arready, rdata, rresp, rvalid;
    endclocking

    clocking mon_cb @(posedge clk);
        default input #1step;
        input awaddr, awvalid, awready, wdata, wstrb, wvalid, wready, bresp, bvalid, bready,
              araddr, arvalid, arready, rdata, rresp, rvalid, rready;
    endclocking
endinterface
