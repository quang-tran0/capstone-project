// BF1-BF9 together: random writes, commits, reads, releases and rd_ready.
// A read and a write of the same bank address in one cycle is not specified (BF2), so
// the test never issues one when the read and write banks are the same.
// +NUM_ITEMS=<cycles>, default 20000.
task automatic bt_random_test();
    int num_items = tb_plusarg_int("NUM_ITEMS", 20000);
    int wa, ra;
    bit wr, rd;
    bt_reset();
    for (int n = 0; n < num_items; n++) begin
        wa = $urandom_range(0, BT_BANK_DEPTH - 1);
        ra = $urandom_range(0, BT_BANK_DEPTH - 1);
        wr = $urandom_range(0, 1);
        rd = $urandom_range(0, 1);
        if (wr && rd && ra == wa && bt_m_wptr == bt_m_rptr) ra = (ra + 1) % BT_BANK_DEPTH;
        bt_cycle(wr, wa, buf_random_beat(), $urandom_range(0, 31) == 0, rd, ra,
                 $urandom_range(0, 31) == 0, $urandom_range(0, 3) != 0, n % 4999 != 4998);
    end
    while (bt_expect.size() != 0) bt_idle();
endtask
