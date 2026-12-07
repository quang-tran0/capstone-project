// Practical bound K = 1536: +-127 codes give |acc| = 24 774 144 < 2^25.
task automatic sa_max_k_test();
    sa_reset();
    sa_run_matrix(SA_MAX_K, 2, 0, 0);
    sa_run_matrix(SA_MAX_K, 3, 0, 0);
endtask
