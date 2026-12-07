// SK3: with step_en = 0 the delayed lanes hold their data and valid while the
// inputs change on every lane, and the beat present at the next enabled edge
// is the one accepted.
task automatic skew_stall_test();
    skew_reset();
    for (int t = 0; t < 4 * SKEW_LANES; t++) begin
        skew_cycle(1, '1, 0);
        if (t % 3 == 1) repeat (t % 4 + 1) skew_cycle(0, skew_random_valid(), 0);
    end
    // Stall right after reset, before any beat was accepted.
    skew_reset();
    repeat (3) skew_cycle(0, '1, 0);
    repeat (SKEW_LANES + 1) skew_cycle(1, '1, 0);
endtask
