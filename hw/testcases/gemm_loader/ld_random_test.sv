// LD1-LD8: random dimensions (K up to 40, MT up to 8, NT up to 6, BATCH up to 4),
// random tvalid, bank availability and release delays, and one job with K = 1536.
// +NUM_ITEMS=<jobs>, default 12.
task automatic ld_random_test();
    int num_items = tb_plusarg_int("NUM_ITEMS", 12);
    ld_reset();
    for (int n = 0; n < num_items; n++) begin
        ld_make_job($urandom_range(1, 40), $urandom_range(1, 8), $urandom_range(1, 6),
                    $urandom_range(1, 4), $urandom_range(0, 1));
        ld_run($urandom_range(30, 100), $urandom_range(20, 100), $urandom_range(0, 40));
    end
    ld_make_job(1536, 1, 2, 1, 1);
    ld_run(90, 80, 3);
endtask
