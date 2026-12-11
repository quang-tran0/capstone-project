// BF1: reset empties the read pipeline: rd_valid = 0 and no request in flight is
// answered. The memory keeps its contents.
task automatic ab_reset_test();
    ab_reset();
    for (int a = 0; a < 8; a++) ab_cycle(1, a, buf_random_beat(), 0, 0, 1);
    for (int a = 0; a < 6; a++) ab_cycle(0, 0, '0, 1, a, 0);   // fill the pipeline, stalled
    ab_cycle(0, 0, '0, 0, 0, 1, 0);                             // reset
    repeat (5) begin
        ab_cycle(0, 0, '0, 0, 0, 1);
        if (ab_rd_valid !== 1'b0) tb_error("data after reset");
    end
    for (int a = 0; a < 8; a++) ab_cycle(0, 0, '0, 1, a, 1);   // contents survived
    ab_flush();
endtask
