`timescale 1ns/1ps

// AXI4-Stream bus with TDATA, TVALID, TREADY and TLAST (the signals tpu_top uses).
//
// mst_cb: what a master drives. slv_cb: what a slave drives. mon_cb: sampling only.
// Inputs are sampled just before the clock edge, outputs change 1 ns after it.
// SystemVerilog does not allow a module inside an interface, so tb_top instantiates
// hw/sva/axis_protocol_sva next to each instance of this interface.
interface axis_if #(parameter int DATA_W = 128) (input logic clk, input logic rst_n);
    logic [DATA_W-1:0] tdata;
    logic              tvalid;
    logic              tready;
    logic              tlast;

    clocking mst_cb @(posedge clk);
        default input #1step output #1;
        output tdata, tvalid, tlast;
        input  tready;
    endclocking

    clocking slv_cb @(posedge clk);
        default input #1step output #1;
        output tready;
        input  tdata, tvalid, tlast;
    endclocking

    clocking mon_cb @(posedge clk);
        default input #1step;
        input tdata, tvalid, tready, tlast;
    endclocking
endinterface
