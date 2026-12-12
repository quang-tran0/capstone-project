`timescale 1ns/1ps

// AXI4-Lite protocol checker (ARM IHI 0022, AXI4-Lite subset). It only reads
// signals, so it can be bound to any AXI4-Lite slave or instantiated next to a
// UVM interface. Every failure prints "[SVA]" so the simulation scripts can
// count it as a test failure.
//
//   AXIL1  on each of AW, W, B, AR, R: VALID stays high until the handshake
//   AXIL2  the payload of each channel does not change while VALID waits for READY
//   AXIL3  every VALID and READY is never X/Z out of reset
//   AXIL4  the payload of each channel is never X/Z while its VALID is high
//   AXIL5  BVALID only after both the AW and the W of that write were accepted;
//          RVALID only after the AR of that read was accepted
//   AXIL6  BRESP and RRESP are never EXOKAY (not allowed in AXI4-Lite)
//   AXIL7  VALIDs are low during reset: master side (AW, W, AR) with
//          CHECK_MASTER_RESET, slave side (B, R) with CHECK_SLAVE_RESET
//   AXIL8  each VALID waits at most MAX_WAIT cycles for READY (MAX_WAIT > 0)
module axil_protocol_sva #(
    parameter int ADDR_W             = 32,
    parameter bit CHECK_MASTER_RESET = 1'b1,
    parameter bit CHECK_SLAVE_RESET  = 1'b1,
    parameter int MAX_WAIT           = 0
) (
    input logic              clk,
    input logic              rst_n,
    input logic [ADDR_W-1:0] awaddr,
    input logic              awvalid,
    input logic              awready,
    input logic [31:0]       wdata,
    input logic [3:0]        wstrb,
    input logic              wvalid,
    input logic              wready,
    input logic [1:0]        bresp,
    input logic              bvalid,
    input logic              bready,
    input logic [ADDR_W-1:0] araddr,
    input logic              arvalid,
    input logic              arready,
    input logic [31:0]       rdata,
    input logic [1:0]        rresp,
    input logic              rvalid,
    input logic              rready
);
    localparam logic [1:0] EXOKAY = 2'b01;

    // High once reset has been sampled at a clock edge: synchronous-reset registers have
    // cleared from the following edge on. ($past() alone would also fire on the very first
    // edge, before any register has seen the reset.)
    bit in_reset_q = 1'b0;
    always_ff @(posedge clk) begin
        in_reset_q <= !rst_n;
    end

    // Rules are off during reset and in the cycle after it: a synchronous reset seen at an
    // edge only clears the registers at that edge, so a short reset pulse (e.g. tpu_top's
    // soft reset) would otherwise look like a VALID dropped without its handshake.
    wire chk_off = !rst_n || in_reset_q;

    // ---------------- AXIL1, AXIL2: VALID and payload hold until READY ----------------
    a_axil1_aw_hold: assert property (@(posedge clk) disable iff (chk_off)
        awvalid && !awready |=> awvalid)
        else begin
            $error("[SVA] AXIL1 %m: AWVALID dropped before AWREADY");
        end
    a_axil1_w_hold: assert property (@(posedge clk) disable iff (chk_off)
        wvalid && !wready |=> wvalid)
        else begin
            $error("[SVA] AXIL1 %m: WVALID dropped before WREADY");
        end
    a_axil1_b_hold: assert property (@(posedge clk) disable iff (chk_off)
        bvalid && !bready |=> bvalid)
        else begin
            $error("[SVA] AXIL1 %m: BVALID dropped before BREADY");
        end
    a_axil1_ar_hold: assert property (@(posedge clk) disable iff (chk_off)
        arvalid && !arready |=> arvalid)
        else begin
            $error("[SVA] AXIL1 %m: ARVALID dropped before ARREADY");
        end
    a_axil1_r_hold: assert property (@(posedge clk) disable iff (chk_off)
        rvalid && !rready |=> rvalid)
        else begin
            $error("[SVA] AXIL1 %m: RVALID dropped before RREADY");
        end

    a_axil2_aw_stable: assert property (@(posedge clk) disable iff (chk_off)
        awvalid && !awready |=> $stable(awaddr))
        else begin
            $error("[SVA] AXIL2 %m: AWADDR changed while waiting for AWREADY");
        end
    a_axil2_w_stable: assert property (@(posedge clk) disable iff (chk_off)
        wvalid && !wready |=> $stable(wdata) && $stable(wstrb))
        else begin
            $error("[SVA] AXIL2 %m: WDATA/WSTRB changed while waiting for WREADY");
        end
    a_axil2_b_stable: assert property (@(posedge clk) disable iff (chk_off)
        bvalid && !bready |=> $stable(bresp))
        else begin
            $error("[SVA] AXIL2 %m: BRESP changed while waiting for BREADY");
        end
    a_axil2_ar_stable: assert property (@(posedge clk) disable iff (chk_off)
        arvalid && !arready |=> $stable(araddr))
        else begin
            $error("[SVA] AXIL2 %m: ARADDR changed while waiting for ARREADY");
        end
    a_axil2_r_stable: assert property (@(posedge clk) disable iff (chk_off)
        rvalid && !rready |=> $stable(rdata) && $stable(rresp))
        else begin
            $error("[SVA] AXIL2 %m: RDATA/RRESP changed while waiting for RREADY");
        end

    // ---------------- AXIL3, AXIL4: no X/Z ----------------
    a_axil3_ctrl_known: assert property (@(posedge clk) disable iff (chk_off)
        !$isunknown({awvalid, awready, wvalid, wready, bvalid, bready,
                     arvalid, arready, rvalid, rready}))
        else begin
            $error("[SVA] AXIL3 %m: a VALID or READY is X/Z");
        end
    a_axil4_aw_known: assert property (@(posedge clk) disable iff (chk_off)
        awvalid |-> !$isunknown(awaddr))
        else begin
            $error("[SVA] AXIL4 %m: AWADDR is X/Z while AWVALID is high");
        end
    a_axil4_w_known: assert property (@(posedge clk) disable iff (chk_off)
        wvalid |-> !$isunknown({wdata, wstrb}))
        else begin
            $error("[SVA] AXIL4 %m: WDATA/WSTRB is X/Z while WVALID is high");
        end
    a_axil4_b_known: assert property (@(posedge clk) disable iff (chk_off)
        bvalid |-> !$isunknown(bresp))
        else begin
            $error("[SVA] AXIL4 %m: BRESP is X/Z while BVALID is high");
        end
    a_axil4_ar_known: assert property (@(posedge clk) disable iff (chk_off)
        arvalid |-> !$isunknown(araddr))
        else begin
            $error("[SVA] AXIL4 %m: ARADDR is X/Z while ARVALID is high");
        end
    a_axil4_r_known: assert property (@(posedge clk) disable iff (chk_off)
        rvalid |-> !$isunknown({rdata, rresp}))
        else begin
            $error("[SVA] AXIL4 %m: RDATA/RRESP is X/Z while RVALID is high");
        end

    // ---------------- AXIL5: responses follow their requests ----------------
    // Accepted requests minus completed responses, per channel.
    int unsigned aw_open, w_open, ar_open;
    wire aw_hs = awvalid && awready;
    wire w_hs  = wvalid  && wready;
    wire b_hs  = bvalid  && bready;
    wire ar_hs = arvalid && arready;
    wire r_hs  = rvalid  && rready;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            aw_open <= 0;
            w_open  <= 0;
            ar_open <= 0;
        end else begin
            aw_open <= aw_open + aw_hs - b_hs;
            w_open  <= w_open  + w_hs  - b_hs;
            ar_open <= ar_open + ar_hs - r_hs;
        end
    end

    a_axil5_b_after_aw_w: assert property (@(posedge clk) disable iff (chk_off)
        bvalid |-> aw_open > 0 && w_open > 0)
        else begin
            $error("[SVA] AXIL5 %m: BVALID without an accepted AW and W");
        end
    a_axil5_r_after_ar: assert property (@(posedge clk) disable iff (chk_off)
        rvalid |-> ar_open > 0)
        else begin
            $error("[SVA] AXIL5 %m: RVALID without an accepted AR");
        end

    // ---------------- AXIL6: legal responses ----------------
    a_axil6_bresp: assert property (@(posedge clk) disable iff (chk_off)
        bvalid |-> bresp != EXOKAY)
        else begin
            $error("[SVA] AXIL6 %m: BRESP = EXOKAY");
        end
    a_axil6_rresp: assert property (@(posedge clk) disable iff (chk_off)
        rvalid |-> rresp != EXOKAY)
        else begin
            $error("[SVA] AXIL6 %m: RRESP = EXOKAY");
        end

    // ---------------- AXIL7: idle during reset ----------------
    if (CHECK_MASTER_RESET) begin : g_master_reset
        a_axil7_master_idle: assert property (@(posedge clk)
            !rst_n && in_reset_q |-> !(awvalid || wvalid || arvalid))
            else begin
                $error("[SVA] AXIL7 %m: AWVALID, WVALID or ARVALID high during reset");
            end
    end
    if (CHECK_SLAVE_RESET) begin : g_slave_reset
        a_axil7_slave_idle: assert property (@(posedge clk)
            !rst_n && in_reset_q |-> !(bvalid || rvalid))
            else begin
                $error("[SVA] AXIL7 %m: BVALID or RVALID high during reset");
            end
    end

    // ---------------- AXIL8: bounded wait (optional) ----------------
    if (MAX_WAIT > 0) begin : g_wait
        int unsigned aw_wait, w_wait, b_wait, ar_wait, r_wait;
        always_ff @(posedge clk) begin
            aw_wait <= (!rst_n || !awvalid || awready) ? 0 : aw_wait + 1;
            w_wait  <= (!rst_n || !wvalid  || wready)  ? 0 : w_wait  + 1;
            b_wait  <= (!rst_n || !bvalid  || bready)  ? 0 : b_wait  + 1;
            ar_wait <= (!rst_n || !arvalid || arready) ? 0 : ar_wait + 1;
            r_wait  <= (!rst_n || !rvalid  || rready)  ? 0 : r_wait  + 1;
        end

        a_axil8_wait: assert property (@(posedge clk) disable iff (chk_off)
            aw_wait < MAX_WAIT && w_wait < MAX_WAIT && b_wait < MAX_WAIT &&
            ar_wait < MAX_WAIT && r_wait < MAX_WAIT)
            else begin
                $error("[SVA] AXIL8 %m: a VALID waited %0d cycles for READY", MAX_WAIT);
            end
    end

    // ---------------- Coverage ----------------
    c_write:          cover property (@(posedge clk) disable iff (chk_off) b_hs);
    c_read:           cover property (@(posedge clk) disable iff (chk_off) r_hs);
    c_aw_before_w:    cover property (@(posedge clk) disable iff (chk_off)
        aw_hs && !w_hs && w_open == 0);
    c_w_before_aw:    cover property (@(posedge clk) disable iff (chk_off)
        w_hs && !aw_hs && aw_open == 0);
    c_b_backpressure: cover property (@(posedge clk) disable iff (chk_off) bvalid && !bready);
    c_r_backpressure: cover property (@(posedge clk) disable iff (chk_off) rvalid && !rready);
    c_error_resp:     cover property (@(posedge clk) disable iff (chk_off)
        (b_hs && bresp[1]) || (r_hs && rresp[1]));
endmodule
