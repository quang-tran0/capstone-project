// SK1-SK5 together: random data, valids, stalls (25 %) and a reset every 101
// cycles. +NUM_ITEMS=<cycles>, default 5000.
task automatic skew_random_test();
    int num_items = tb_plusarg_int("NUM_ITEMS", 5000);
    skew_reset();
    for (int n = 0; n < num_items; n++)
        skew_cycle($urandom_range(0, 3) != 0, skew_random_valid(), 0, n % 101 != 100);
endtask
