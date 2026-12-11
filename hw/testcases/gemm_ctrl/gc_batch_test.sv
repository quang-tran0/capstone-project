// GC6: sub-jobs back to back (BATCH = 4 and 12): A and the Row Table are reused, so each
// sub-job may only be loaded after the controller releases the previous one; results
// must use the A of their own sub-job.
task automatic gc_batch_test();
    gc_reset();
    gc_make_job(6, 2, 2, 4);
    gc_run();
    gc_make_job(3, 1, 2, 12);
    gc_run(80, 80);
endtask
