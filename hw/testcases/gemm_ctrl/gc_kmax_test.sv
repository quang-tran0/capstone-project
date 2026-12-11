// GC8 at full depth: K = 1536 (FFN2), MT = 2, NT = 2: A addresses up to 1536 + 1535, B
// addresses up to 1535 and the header at 1536 .. 1541 of the same bank.
task automatic gc_kmax_test();
    gc_reset();
    gc_make_job(1536, 2, 2, 1);
    gc_run(90, 90);
endtask
