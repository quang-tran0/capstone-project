`timescale 1ns/1ps

// AXI4-Stream protocol checker (ARM IHI 0051, TVALID/TREADY handshake rules).
// It only reads signals, so it can be bound to any block with a stream port or
// instantiated next to a UVM interface. Every failure prints "[SVA]" so the
// simulation scripts can count it as a test failure.
//
//   AXIS1  once TVALID is high it stays high until the handshake
//   AXIS2  TDATA and TLAST do not change while TVALID waits for TREADY
//   AXIS3  TVALID and TREADY are never X/Z out of reset
//   AXIS4  TDATA and TLAST are never X/Z while TVALID is high
//   AXIS5  TVALID is low during reset                     (CHECK_RESET = 1)
//   AXIS6  TVALID waits at most MAX_WAIT cycles for TREADY (MAX_WAIT > 0)
module axis_protocol_sva #(
    parameter int DATA_W      = 128,
    parameter bit CHECK_RESET = 1'b1,
    parameter int MAX_WAIT    = 0
) (
    input logic              clk,
    input logic              rst_n,
    input logic [DATA_W-1:0] tdata,
    input logic              tvalid,
    input logic              tready,
    input logic              tlast
);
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

    a_axis1_valid_hold: assert property (@(posedge clk) disable iff (chk_off)
        tvalid && !tready |=> tvalid)
        else begin
            $error("[SVA] AXIS1 %m: TVALID dropped before TREADY");
        end

    a_axis2_payload_stable: assert property (@(posedge clk) disable iff (chk_off)
        tvalid && !tready |=> $stable(tdata) && $stable(tlast))
        else begin
            $error("[SVA] AXIS2 %m: TDATA/TLAST changed while waiting for TREADY");
        end

    a_axis3_ctrl_known: assert property (@(posedge clk) disable iff (chk_off)
        !$isunknown({tvalid, tready}))
        else begin
            $error("[SVA] AXIS3 %m: TVALID or TREADY is X/Z");
        end

    a_axis4_payload_known: assert property (@(posedge clk) disable iff (chk_off)
        tvalid |-> !$isunknown({tdata, tlast}))
        else begin
            $error("[SVA] AXIS4 %m: TDATA or TLAST is X/Z while TVALID is high");
        end

    if (CHECK_RESET) begin : g_reset
        a_axis5_reset_idle: assert property (@(posedge clk)
            !rst_n && in_reset_q |-> !tvalid)
            else begin
                $error("[SVA] AXIS5 %m: TVALID high during reset");
            end
    end

    if (MAX_WAIT > 0) begin : g_wait
        int unsigned wait_cnt;
        always_ff @(posedge clk) begin
            if (!rst_n || !tvalid || tready) begin
                wait_cnt <= 0;
            end else begin
                wait_cnt <= wait_cnt + 1;
            end
        end

        a_axis6_wait: assert property (@(posedge clk) disable iff (chk_off)
            wait_cnt < MAX_WAIT)
            else begin
                $error("[SVA] AXIS6 %m: TVALID waited %0d cycles for TREADY", MAX_WAIT);
            end
    end

    // Coverage: the corner cases a stream test is expected to reach.
    c_handshake:    cover property (@(posedge clk) disable iff (chk_off) tvalid && tready);
    c_backpressure: cover property (@(posedge clk) disable iff (chk_off) tvalid && !tready);
    c_back_to_back: cover property (@(posedge clk) disable iff (chk_off)
        tvalid && tready ##1 tvalid && tready);
    c_last:         cover property (@(posedge clk) disable iff (chk_off) tvalid && tready && tlast);
endmodule
