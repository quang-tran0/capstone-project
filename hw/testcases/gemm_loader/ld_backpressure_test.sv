// LD6: random tvalid and b_bank_ready: s_tready is 0 while no bank is free, no beat
// is lost or written twice, no B write without a free bank.
task automatic ld_backpressure_test();
    ld_reset();
    ld_make_job(9, 2, 4, 2, 1);
    ld_run(50, 40, 5);
    ld_make_job(1, 1, 5, 3, 0);
    ld_run(70, 20, 2);
endtask
