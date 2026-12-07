// Full FIFO: a write is rejected unless a read is accepted on the same edge;
// simultaneous push/pop sustains one word per cycle across pointer wraps.
task automatic fifo_full_test();
    fifo_reset();
    for (int i = 0; i < FIFO_DEPTH; i++)
        fifo_cycle(1, 0, FIFO_DATA_WIDTH'(i + 1));
    fifo_cycle(1, 0, '1);                // full write must not overwrite data
    for (int i = 0; i < 3*FIFO_DEPTH; i++)
        fifo_cycle(1, 1, FIFO_DATA_WIDTH'(i + 100));
    repeat (FIFO_DEPTH) fifo_cycle(0, 1, '0);
    fifo_cycle(0, 1, '0);                // drained: read ignored
endtask
