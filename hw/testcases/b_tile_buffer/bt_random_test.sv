// BF1-BF9 together: random writes, commits, reads, releases and rd_ready.
// +NUM_ITEMS=<cycles>, default 20000.
task automatic bt_random_test();
    int num_items = tb_plusarg_int("NUM_ITEMS", 20000);
    bt_reset();
    for (int n = 0; n < num_items; n++)
        bt_cycle($urandom_range(0, 1), $urandom_range(0, BT_BANK_DEPTH - 1), buf_random_beat(),
                 $urandom_range(0, 31) == 0, $urandom_range(0, 1),
                 $urandom_range(0, BT_BANK_DEPTH - 1), $urandom_range(0, 31) == 0,
                 $urandom_range(0, 3) != 0, n % 4999 != 4998);
    while (bt_expect.size() != 0) bt_idle();
endtask
