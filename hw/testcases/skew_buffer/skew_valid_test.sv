// SK4: each lane's valid is delayed with its data, independently of the other
// lanes; invalid beats still carry (and shift) their data.
task automatic skew_valid_test();
    skew_reset();
    // Walking single valid lane, then walking single invalid lane.
    for (int i = 0; i < SKEW_LANES; i++)
        skew_cycle(1, SKEW_LANES'(1) << i, 1);
    for (int i = 0; i < SKEW_LANES; i++)
        skew_cycle(1, ~(SKEW_LANES'(1) << i), 1);
    // Random per-lane valids.
    repeat (4 * SKEW_LANES) skew_cycle(1, skew_random_valid(), 0);
    repeat (SKEW_LANES) skew_cycle(1, '0, 0);
endtask
