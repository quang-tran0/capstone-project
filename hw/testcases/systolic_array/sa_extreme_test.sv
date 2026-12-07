// Symmetric INT8 extremes (+-127), with and without stalls.
task automatic sa_extreme_test();
    sa_reset();
    sa_run_matrix(16, 2, 1, 0);
    sa_run_matrix(16, 2, 0, 1);
endtask
