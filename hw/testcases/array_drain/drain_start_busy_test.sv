// DR6: start while busy is ignored; a start held high starts the next tile
// only after busy has fallen.
task automatic drain_start_busy_test();
    drain_reset();
    drain_fill_random();
    drain_cycle(1, 1);
    repeat (DR_ROWS / 2) drain_cycle(1, 1);   // starts during the drain
    while (drain_busy) drain_cycle(1, 1);
    drain_cycle(1, 1);                        // accepted now
    drain_flush();
endtask
