// Jobs through the whole PL as the PS runs them: one tile; a weight-job shape (tlast also
// at the end of the ROW section, i.e. two MM2S transfers); batched heads (BATCH = 12);
// jobs with overflowing fields (STATUS.OVERFLOW); all with random stream back-pressure.
task automatic top_job_test();
    top_reset();
    gc_make_job(8, 1, 1, 1);
    top_run();
    gc_make_job(24, 3, 4, 1, 1, 1);
    top_run(70, 60);
    gc_make_job(4, 2, 2, 12);
    top_run(80, 80);
    gc_make_job(10, 2, 2, 1, 0);
    top_run(60, 50);
    for (int n = 0; n < tb_plusarg_int("NUM_ITEMS", 4); n++) begin
        gc_make_job($urandom_range(1, 40), $urandom_range(1, 8), $urandom_range(1, 4),
                    $urandom_range(1, 3), $urandom_range(0, 1), $urandom_range(0, 1));
        top_run($urandom_range(30, 100), $urandom_range(30, 100));
    end
endtask
