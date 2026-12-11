// OP1-OP7: random job sizes (MT up to 8, NT up to 6, BATCH up to 3) back to back, with
// random in_valid, m_tready and overflow bits, and one full-size dimension check
// (MT = 8, NT = 96, BATCH = 12: tile count 9216, only the count is long, so in_valid
// and m_tready are 100 %). +NUM_ITEMS=<jobs>, default 10.
task automatic op_random_test();
    int num_items = tb_plusarg_int("NUM_ITEMS", 10);
    op_reset();
    for (int n = 0; n < num_items; n++)
        op_run($urandom_range(1, 8), $urandom_range(1, 6), $urandom_range(1, 3),
               $urandom_range(20, 100), $urandom_range(20, 100), $urandom_range(0, 30));
    op_run(8, 96, 12);
endtask
