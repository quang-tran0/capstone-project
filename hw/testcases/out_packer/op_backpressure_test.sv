// OP3, OP6: heavy back-pressure (m_tready 20 %) with rows offered every cycle, so the FIFO
// fills and the row input stops; no beat is lost, repeated or reordered, overflow pulses
// follow the rows that carry an overflow bit.
task automatic op_backpressure_test();
    op_reset();
    op_run(2, 2, 2, 100, 20, 25);
    op_run(1, 3, 1, 50, 10, 50);
endtask
