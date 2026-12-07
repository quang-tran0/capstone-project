// B = identity: C must equal A (catches swapped rows/columns in the mesh).
task automatic sa_identity_test();
    sa_reset();
    sa_run_matrix(16, 3, 0, 0);   // leave non-zero sums so the clear is checked
    sa_run_matrix(16, 1, 0, 0);
    sa_run_matrix(16, 1, 1, 0);
endtask
