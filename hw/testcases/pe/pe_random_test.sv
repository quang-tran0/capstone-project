// All requirements: random cycles with rare reset and clear.
// +NUM_ITEMS=<cycles>, default 20000.
task automatic pe_random_test();
    int num_items = tb_plusarg_int("NUM_ITEMS", 20000);
    pe_reset();
    repeat (num_items)
        pe_step($urandom_range(0, 999) == 0,   // 0.1% reset
                $urandom_range(0, 9) < 8,      // 80% step_en
                $urandom_range(0, 49) == 0,    // 2% clear
                pe_pick(), pe_pick(),
                $urandom_range(0, 9) < 7,      // 70% a_valid
                $urandom_range(0, 9) < 7);     // 70% b_valid
endtask
