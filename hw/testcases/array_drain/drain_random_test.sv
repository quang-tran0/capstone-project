// DR1-DR7 together: random start, ready and a reset every 211 cycles; new
// accumulator contents whenever the drain is idle. +NUM_ITEMS=<cycles>, default 5000.
task automatic drain_random_test();
    int num_items = tb_plusarg_int("NUM_ITEMS", 5000);
    drain_reset();
    for (int n = 0; n < num_items; n++) begin
        if (!drain_busy) drain_fill_random();
        drain_cycle($urandom_range(0, 3) == 0, $urandom_range(0, 3) != 0, n % 211 != 210);
    end
    drain_flush(1);
endtask
