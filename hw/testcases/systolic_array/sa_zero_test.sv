// All-zero operands: every PE must stay at 0.
task automatic sa_zero_test();
    sa_run_matrix(16, 0, 0, 1);
    sa_run_matrix(16, 0, 1, 0);
endtask
