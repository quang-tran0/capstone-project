// GC1-GC5: one tile (K = 4), then a job of 2 row tiles x 3 column tiles: every result
// beat in the output order, tlast, done, and every block idle at the end.
task automatic gc_basic_test();
    gc_reset();
    gc_make_job(4, 1, 1, 1);
    gc_run();
    gc_make_job(9, 2, 3, 1, 1, 1);
    gc_run();
endtask
