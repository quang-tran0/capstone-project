// SK1: reset clears every delayed valid, also when step_en = 1 and the stages
// hold valid beats; lane 0 keeps following the input during reset.
task automatic skew_reset_test();
    skew_reset();
    // Fill every stage with valid beats, then reset in the middle.
    repeat (SKEW_LANES + 2) skew_cycle(1, '1, 1);
    skew_cycle(1, '1, 1, 0);
    // Valids must come back one lane per step.
    repeat (SKEW_LANES + 1) skew_cycle(1, '1, 1);
    // Reset during a stall.
    skew_cycle(0, '1, 1, 0);
    repeat (SKEW_LANES + 1) skew_cycle(1, '1, 1);
endtask
