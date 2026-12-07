// SK2, SK5: with step_en held at 1, lane i shows the beat of i steps earlier; a
// single valid beat comes out as a diagonal over LANES steps.
task automatic skew_delay_test();
    skew_reset();
    // Back-to-back valid beats (a full tile edge, K = 3*LANES).
    repeat (3 * SKEW_LANES) skew_cycle(1, '1, 1);
    repeat (SKEW_LANES) skew_cycle(1, '0, 1);   // flush
    // One isolated valid beat.
    skew_cycle(1, '1, 1);
    repeat (SKEW_LANES) skew_cycle(1, '0, 1);
endtask
