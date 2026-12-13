// OE2-OE4, QU1-QU6, SM1-SM6, LN1-LN7, GE1-GE4: random jobs of every operator back to back
// (random length, rows, padding lanes, tvalid and m_tready), checked against the SV models.
// +NUM_ITEMS=<jobs> (default 40)
task automatic oe_random_test();
    int jobs = tb_plusarg_int("NUM_ITEMS", 40);
    logic [2:0] op;
    int len, rows;
    oe_reset();
    for (int j = 0; j < jobs; j++) begin
        op   = 3'($urandom_range(1, 4));
        len  = oe_random_len(op);
        rows = $urandom_range(1, (len > 400) ? 3 : 8);
        oe_random_job(op, len, rows);
        oe_run(op, len, rows, $urandom_range(30, 100), $urandom_range(30, 100));
    end
endtask
