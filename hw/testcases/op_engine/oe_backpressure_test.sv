// OE4, RB5: sparse tvalid and m_tready (10 to 30 %), and m_tready held low for long
// stretches: no beat lost, repeated or reordered, for every operator.
task automatic oe_backpressure_test();
    oe_reset();
    for (int op = 1; op <= 4; op++) begin
        oe_random_job(3'(op), 33, 5);
        oe_run(3'(op), 33, 5, 100, 10);
        oe_random_job(3'(op), 100, 3);
        oe_run(3'(op), 100, 3, 15, 30);
        oe_random_job(3'(op), 4, 9);
        oe_run(3'(op), 4, 9, 30, 15);
    end
endtask
