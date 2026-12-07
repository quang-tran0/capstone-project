// Random INT8 tiles (including -128) of several depths, with and without
// stalls, started by clear or by reset.
// +NUM_ITEMS=<extra random tiles>, default 4.
task automatic sa_random_gemm_test();
    int num_items = tb_plusarg_int("NUM_ITEMS", 4);
    sa_reset();
    sa_run_matrix(1, 3, 1, 0);
    sa_run_matrix(16, 3, 0, 0);
    sa_run_matrix(19, 3, 1, 0);
    sa_run_matrix(33, 3, 1, 1);
    repeat (num_items)
        sa_run_matrix($urandom_range(1, 64), 3, $urandom_range(0, 1), $urandom_range(0, 1));
endtask
