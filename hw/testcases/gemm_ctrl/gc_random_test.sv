// GC1-GC8: random jobs (K up to 40, MT up to 8, NT up to 5, BATCH up to 3) with random
// tvalid and m_tready, any field values in some, back to back; reset between some jobs.
// +NUM_ITEMS=<jobs>, default 8.
task automatic gc_random_test();
    int num_items = tb_plusarg_int("NUM_ITEMS", 8);
    gc_reset();
    for (int n = 0; n < num_items; n++) begin
        gc_make_job($urandom_range(1, 40), $urandom_range(1, 8), $urandom_range(1, 5),
                    $urandom_range(1, 3), $urandom_range(0, 1), $urandom_range(0, 1));
        gc_run($urandom_range(30, 100), $urandom_range(20, 100));
        if ($urandom_range(0, 3) == 0) gc_reset();
    end
endtask
