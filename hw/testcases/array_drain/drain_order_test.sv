// DR2, DR7: with out_ready = 1 the rows come out in order 0 .. ROWS-1, one per
// cycle, out_last on the last row; busy lasts exactly ROWS cycles after the
// start edge and the first row is valid after the first edge that follows it.
task automatic drain_order_test();
    drain_reset();
    for (int tile = 0; tile < 3; tile++) begin
        int busy_cycles = 0, first_valid = -1, rows_before = drain_rows_out;
        drain_fill_random();
        drain_cycle(1, 1);
        for (int c = 1; c <= DR_ROWS + 2; c++) begin
            if (drain_busy) busy_cycles++;
            if (first_valid < 0 && drain_out_valid) first_valid = c;
            drain_cycle(0, 1);
        end
        if (busy_cycles != DR_ROWS)
            tb_error($sformatf("tile %0d: busy for %0d cycles, expected %0d", tile, busy_cycles, DR_ROWS));
        if (first_valid != 2)   // c = 1 is the state right after the start edge
            tb_error($sformatf("tile %0d: first row valid at check %0d, expected 2", tile, first_valid));
        if (drain_rows_out - rows_before != DR_ROWS)
            tb_error($sformatf("tile %0d: %0d rows out, expected %0d", tile,
                               drain_rows_out - rows_before, DR_ROWS));
    end
endtask
