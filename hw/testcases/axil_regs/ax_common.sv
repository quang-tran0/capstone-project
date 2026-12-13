// axil_regs helpers. Requirements AX1-AX8: docs/hw/axil_regs.md.
//
// AXI4-Lite master tasks. The request signals ax_aw*, ax_w*, ax_ar*, ax_bready, ax_rready
// drive both axil_regs (block tests) and tpu_top (top tests); ax_target selects whose
// responses the tasks look at (0: axil_regs, 1: tpu_top). Only the block under test is
// out of reset. Inputs change on the falling edge; outputs are sampled 1 ns after it.

bit ax_target = 0;

localparam logic [5:0] AX_CTRL = 6'h00, AX_STATUS = 6'h04, AX_DIM_K = 6'h08, AX_DIM_MT = 6'h0C,
                       AX_DIM_NT = 6'h10, AX_BATCH = 6'h14, AX_CYCLES = 6'h18, AX_VERSION_A = 6'h1C,
                       AX_OP = 6'h20, AX_OP_LEN = 6'h24, AX_OP_ROWS = 6'h28;

function automatic bit ax_awready_o(); return ax_target ? top_awready : ax_awready; endfunction
function automatic bit ax_wready_o();  return ax_target ? top_wready  : ax_wready;  endfunction
function automatic bit ax_bvalid_o();  return ax_target ? top_bvalid  : ax_bvalid;  endfunction
function automatic bit ax_arready_o(); return ax_target ? top_arready : ax_arready; endfunction
function automatic bit ax_rvalid_o();  return ax_target ? top_rvalid  : ax_rvalid;  endfunction
function automatic logic [31:0] ax_rdata_o(); return ax_target ? top_rdata : ax_rdata; endfunction
function automatic logic [1:0]  ax_resp_o(input bit read);
    if (read) return ax_target ? top_rresp : ax_rresp;
    return ax_target ? top_bresp : ax_bresp;
endfunction

// Write. aw_delay / w_delay: cycles before the address / data are offered; b_delay:
// cycles before bready. Returns after the response handshake.
task automatic ax_write(input logic [5:0] addr, input logic [31:0] data,
                        input logic [3:0] strb = 4'hF, input int aw_delay = 0,
                        input int w_delay = 0, input int b_delay = 0);
    bit aw_done = 0, w_done = 0, b_done = 0;
    int c = 0;
    @(negedge clk);
    while (!b_done) begin
        ax_awvalid = !aw_done && c >= aw_delay; ax_awaddr = addr;
        ax_wvalid  = !w_done && c >= w_delay;   ax_wdata = data; ax_wstrb = strb;
        ax_bready  = c >= b_delay;
        #1;
        if (ax_awvalid && ax_awready_o()) aw_done = 1;
        if (ax_wvalid && ax_wready_o())   w_done = 1;
        if (ax_bvalid_o() && ax_bready) begin
            b_done = 1;
            if (!aw_done || !w_done) tb_error("write response before address and data");
            if (ax_resp_o(0) !== 2'b00) tb_error("bresp not OKAY");
        end
        @(negedge clk);
        c++;
        if (c > 1000) begin tb_error($sformatf("write 0x%02h stuck", addr)); break; end
    end
    ax_awvalid = 0; ax_wvalid = 0; ax_bready = 0;
endtask

task automatic ax_read(input logic [5:0] addr, output logic [31:0] data, input int r_delay = 0);
    bit ar_done = 0, r_done = 0;
    int c = 0;
    @(negedge clk);
    while (!r_done) begin
        ax_arvalid = !ar_done; ax_araddr = addr;
        ax_rready  = c >= r_delay;
        #1;
        if (ax_arvalid && ax_arready_o()) ar_done = 1;
        else if (ax_rvalid_o() && ax_rready) begin
            r_done = 1;
            data = ax_rdata_o();
            if (ax_resp_o(1) !== 2'b00) tb_error("rresp not OKAY");
        end
        @(negedge clk);
        c++;
        if (c > 1000) begin tb_error($sformatf("read 0x%02h stuck", addr)); break; end
    end
    ax_arvalid = 0; ax_rready = 0;
endtask

task automatic ax_expect(input logic [5:0] addr, input logic [31:0] exp, input string what = "");
    logic [31:0] d;
    ax_read(addr, d);
    if (d !== exp) tb_error($sformatf("read 0x%02h %s: 0x%08h, expected 0x%08h", addr, what, d, exp));
endtask

task automatic ax_reset();
    ax_target = 0;
    @(negedge clk);
    ax_rst_n = 0; ax_awvalid = 0; ax_wvalid = 0; ax_arvalid = 0; ax_bready = 0; ax_rready = 0;
    ax_busy = 0; ax_done = 0; ax_overflow = 0; ax_proto_err = 0;
    @(posedge clk); #1;
    if (ax_bvalid !== 1'b0 || ax_rvalid !== 1'b0 || ax_start !== 1'b0 || ax_soft_reset !== 1'b0 ||
        ax_irq !== 1'b0)
        tb_error("reset: bvalid, rvalid, start, soft_reset or irq not 0");
    @(negedge clk);
    ax_rst_n = 1;
endtask

// One-cycle pulse on a status input.
task automatic ax_pulse(ref logic sig);
    @(negedge clk); sig = 1; @(negedge clk); sig = 0;
endtask
