// Empty FIFO: reads are ignored, write+read keeps the word (no bypass), and an
// unconsumed head stays stable.
task automatic fifo_empty_test();
    fifo_reset();
    fifo_cycle(0, 1, '0);                // empty read ignored
    fifo_cycle(1, 1, '1);                // empty: write retained, no bypass pop
    repeat (4) fifo_cycle(0, 0, '0);     // head stable
    fifo_cycle(0, 1, '0);
    fifo_cycle(0, 1, '0);                // read on empty again
endtask
