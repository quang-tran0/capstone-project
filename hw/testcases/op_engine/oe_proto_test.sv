// OE6: s_tlast early, late (missing) or on every beat sets proto_err; the job still runs
// by count and every result is correct. A following correct job clears proto_err.
task automatic oe_proto_test();
    oe_reset();
    for (int op = 1; op <= 4; op++) begin
        oe_random_job(3'(op), 20, 3);
        oe_run(3'(op), 20, 3, 100, 100, 0, 1);                       // tlast on beat 0
        oe_random_job(3'(op), 20, 3);
        oe_run(3'(op), 20, 3, 80, 80, 1_000_000, 1);                 // never
        oe_random_job(3'(op), 20, 3);
        oe_run(3'(op), 20, 3, 80, 80, oe_stream.size() - 2, 1);      // one beat early
        oe_random_job(3'(op), 20, 3);
        oe_run(3'(op), 20, 3);                                       // correct
    end
endtask
