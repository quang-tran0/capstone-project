// AX4, AX5: START and SOFT_RESET give one-cycle pulses and read 0; START is ignored while
// BUSY = 1; IRQ_EN reads back; irq = DONE and IRQ_EN.
task automatic ax_ctrl_test();
    int starts = 0, resets = 0;
    ax_reset();
    fork
        begin : count
            forever begin
                @(posedge clk); #0.5;
                if (ax_start) starts++;
                if (ax_soft_reset) resets++;
            end
        end
        begin
            ax_write(AX_CTRL, 1);
            repeat (3) @(negedge clk);
            if (starts != 1) tb_error($sformatf("START gave %0d pulses", starts));
            ax_expect(AX_CTRL, 0, "START self-clearing");
            ax_busy = 1;
            ax_write(AX_CTRL, 1);
            repeat (3) @(negedge clk);
            if (starts != 1) tb_error("START taken while busy");
            ax_busy = 0;
            ax_write(AX_CTRL, 2);
            repeat (3) @(negedge clk);
            if (resets != 1) tb_error($sformatf("SOFT_RESET gave %0d pulses", resets));
            ax_write(AX_CTRL, 1, 4'b1110);                 // byte 0 not written
            repeat (3) @(negedge clk);
            if (starts != 1) tb_error("START without byte 0 strobe");
            disable count;
        end
    join
    // IRQ_EN and irq
    ax_write(AX_CTRL, 4); ax_expect(AX_CTRL, 4, "IRQ_EN");
    if (ax_irq !== 1'b0) tb_error("irq without DONE");
    ax_pulse(ax_done);
    #1; if (ax_irq !== 1'b1) tb_error("irq not set by DONE with IRQ_EN");
    ax_write(AX_CTRL, 0);
    #1; if (ax_irq !== 1'b0) tb_error("irq with IRQ_EN = 0");
    ax_write(AX_CTRL, 4);
    #1; if (ax_irq !== 1'b1) tb_error("irq not back with IRQ_EN = 1");
    ax_write(AX_STATUS, 2);
    #1; if (ax_irq !== 1'b0) tb_error("irq after DONE cleared");
endtask
