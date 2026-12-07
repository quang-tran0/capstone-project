// Bubbles: invalid lanes that still carry data must be skipped.
// Paired A/B bubbles, then A-only and B-only bubbles (each valid gates alone).
task automatic sa_bubble_test();
    sa_reset();
    sa_run_matrix(19, 4, 1, 0);
    sa_run_matrix(33, 4, 0, 0);
    sa_run_matrix(19, 5, 1, 0);
    sa_run_matrix(19, 6, 1, 0);
    sa_run_matrix(33, 5, 0, 0);
    sa_run_matrix(33, 6, 0, 0);
endtask
