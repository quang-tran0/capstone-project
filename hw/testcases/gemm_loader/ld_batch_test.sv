// LD5: four sub-jobs; the A Buffer and the row table of a sub-job are not overwritten
// before the controller releases them (a_release 100 cycles after a_ready, longer
// than the COL section).
task automatic ld_batch_test();
    ld_reset();
    ld_make_job(7, 3, 2, 4, 0);
    ld_run(100, 100, 100);
endtask
