// GC7: slow input (30 % tvalid) and slow output (15 % m_tready), each alone and both:
// results unchanged, no beat lost.
task automatic gc_backpressure_test();
    gc_reset();
    gc_make_job(12, 3, 3, 2);
    gc_run(30, 100);
    gc_make_job(12, 3, 3, 2);
    gc_run(100, 15);
    gc_make_job(20, 2, 4, 1, 0);
    gc_run(40, 25);
endtask
