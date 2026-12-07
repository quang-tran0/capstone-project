// DR4: out_ready = 0 holds the pending row; no row is lost or repeated, and the
// drain (busy) stops while the output register is full.
task automatic drain_backpressure_test();
    drain_reset();
    drain_fill_random();
    drain_cycle(1, 0);
    // Alternate long and short stalls.
    for (int i = 0; i < 4 * DR_ROWS && (drain_queue.size() != 0 || drain_busy); i++)
        drain_cycle(0, (i % 3) == 2);
    drain_flush(1);
    // Random ready over several tiles.
    repeat (4) begin
        drain_fill_random();
        drain_cycle(1, $urandom_range(0, 1));
        drain_flush(1);
    end
endtask
