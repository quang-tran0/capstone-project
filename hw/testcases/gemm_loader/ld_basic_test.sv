// LD1-LD4: one job (K = 5, MT = 2, NT = 3), tlast at the end of the ROW section and
// of the job: every A and B write, the commit of each COL packet and the row table.
task automatic ld_basic_test();
    ld_reset();
    ld_make_job(5, 2, 3, 1, 1);
    ld_run();
    ld_make_job(3, 1, 1, 1, 0);           // only the final tlast
    ld_run();
endtask
