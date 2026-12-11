// BF2-BF5: writes and reads in the same cycles (different addresses), random
// addresses over the whole depth, random rd_ready. +NUM_ITEMS=<cycles>, default 20000.
task automatic ab_random_test();
    int num_items = tb_plusarg_int("NUM_ITEMS", 20000);
    int wa, ra;
    ab_reset();
    for (int a = 0; a < 64; a++) ab_cycle(1, a * (AB_DEPTH / 64), buf_random_beat(), 0, 0, 1);
    for (int n = 0; n < num_items; n++) begin
        wa = $urandom_range(0, AB_DEPTH - 1);
        ra = $urandom_range(0, AB_DEPTH - 1);
        if (ra == wa) ra = (ra + 1) % AB_DEPTH;
        ab_cycle($urandom_range(0, 1), wa, buf_random_beat(), $urandom_range(0, 1), ra,
                 $urandom_range(0, 4) != 0);
    end
    ab_flush();
endtask
