// AX6, AX7: STATUS flags are set by their sources, BUSY follows its input, writing 1
// clears a flag and writing 0 leaves it, a set in the clearing cycle wins, PROTO_ERR is
// set once per rising edge of proto_err; CYCLES counts from START to the end of BUSY and
// holds.
task automatic ax_status_test();
    ax_reset();
    ax_busy = 1; ax_expect(AX_STATUS, 1, "BUSY"); ax_busy = 0; ax_expect(AX_STATUS, 0);
    ax_pulse(ax_done);     ax_expect(AX_STATUS, 2, "DONE");
    ax_pulse(ax_overflow); ax_expect(AX_STATUS, 6, "OVERFLOW");
    @(negedge clk); ax_proto_err = 1;
    ax_expect(AX_STATUS, 14, "PROTO_ERR");
    ax_write(AX_STATUS, 0);  ax_expect(AX_STATUS, 14, "write 0");
    ax_write(AX_STATUS, 8);  ax_expect(AX_STATUS, 6, "clear PROTO_ERR while proto_err stays 1");
    ax_write(AX_STATUS, 2);  ax_expect(AX_STATUS, 4, "clear DONE");
    ax_write(AX_STATUS, 4);  ax_expect(AX_STATUS, 0, "clear OVERFLOW");
    @(negedge clk); ax_proto_err = 0; @(negedge clk); ax_proto_err = 1;
    ax_expect(AX_STATUS, 8, "PROTO_ERR again on a new rising edge");
    ax_write(AX_STATUS, 15); ax_expect(AX_STATUS, 0, "clear all");
    ax_proto_err = 0;
    // set wins over clear: DONE pulse in the cycle the write is done
    fork
        ax_write(AX_STATUS, 2, 4'hF, 0, 3);
        begin
            // pulse done in the cycle the write is carried out
            do @(negedge clk); while (!u_axil_regs.wr);
            ax_done = 1; @(negedge clk); ax_done = 0;
        end
    join
    ax_expect(AX_STATUS, 2, "set wins over clear");
    ax_write(AX_STATUS, 2);
    // CYCLES: START at the write, BUSY for 37 cycles
    ax_write(AX_CTRL, 1);
    ax_busy = 1;
    repeat (36) @(negedge clk);
    ax_busy = 0;
    repeat (5) @(negedge clk);
    ax_expect(AX_CYCLES, 37, "CYCLES");
    repeat (20) @(negedge clk);
    ax_expect(AX_CYCLES, 37, "CYCLES holds");
endtask
