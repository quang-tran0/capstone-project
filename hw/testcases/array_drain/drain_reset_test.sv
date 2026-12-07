// DR1: reset clears busy and out_valid, also in the middle of a drain with a
// row waiting in the output register.
task automatic drain_reset_test();
    drain_reset();
    drain_fill_random();
    drain_cycle(1, 0);                    // start, nothing accepted downstream
    repeat (3) drain_cycle(0, 0);         // row 0 waits in the output register
    drain_cycle(0, 1, 0);                 // reset
    repeat (3) drain_cycle(0, 1);         // stays idle without a start
    drain_fill_random();
    drain_cycle(1, 1);
    drain_flush();
endtask
