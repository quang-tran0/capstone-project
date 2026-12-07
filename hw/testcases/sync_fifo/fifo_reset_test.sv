// Reset wins over both requests and discards pending contents.
task automatic fifo_reset_test();
    fifo_cycle(1, 1, '1, 0);             // reset with write and read requested
    fifo_cycle(1, 0, fifo_random_word());
    fifo_cycle(1, 0, fifo_random_word());
    fifo_cycle(1, 1, '0, 0);             // reset discards pending contents
    fifo_cycle(0, 1, '0);                // empty again: read ignored
    fifo_cycle(1, 0, fifo_random_word());// works after reset
    fifo_cycle(0, 1, '0);
endtask
