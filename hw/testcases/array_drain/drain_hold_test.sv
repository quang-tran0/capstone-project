// DR3, DR5: each row is sampled when it is copied to the output register.
// Rows already copied may change (the next tile may clear the array as soon as
// busy falls), without affecting the outputs. A new tile can start while the
// last row of the previous one still waits in the output register.
task automatic drain_hold_test();
    drain_reset();
    drain_fill_random();
    drain_cycle(1, 0);
    for (int c = 0; c < 2 * DR_ROWS && drain_busy; c++) begin
        // rows already loaded = rows - (queued rows not yet loaded)
        int loaded = DR_ROWS - (drain_queue.size() - (drain_out_valid ? 1 : 0));
        for (int i = 0; i < loaded; i++)
            for (int j = 0; j < DR_COLS; j++) drain_acc_in[i][j] = drain_random_acc();
        drain_cycle(0, c % 2);
    end
    // busy has fallen: clear the "array" and start the next tile at once,
    // with the last row of the previous tile possibly still pending.
    drain_fill_random();
    drain_cycle(1, 0);
    drain_flush(1);
endtask
