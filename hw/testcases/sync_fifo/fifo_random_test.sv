// Random requests and data with a reset every 97 cycles.
// +NUM_ITEMS=<cycles>, default 1000.
task automatic fifo_random_test();
    int num_items = tb_plusarg_int("NUM_ITEMS", 1000);
    fifo_reset();
    for (int i = 0; i < num_items; i++)
        fifo_cycle($urandom_range(0, 1), $urandom_range(0, 1), fifo_random_word(),
                   i % 97 != 96);
    repeat (FIFO_DEPTH) fifo_cycle(0, 1, '0);
endtask
