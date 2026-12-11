// GC8: with the input and the output never stalled, the controller keeps the GEMM Tile
// busy: after the first tile, a tile command is taken every K + 49 cycles (the tile
// period), across row tiles, column tiles and sub-jobs. Jobs: K = 64, MT = 4, NT = 2;
// K = 16, MT = 2, NT = 3, BATCH = 2 (short tiles, 4 + 16 ROW beats per sub-job).
task automatic gc_timing_test();
    gc_reset();
    gc_make_job(64, 4, 2, 1);
    gc_run();
    gc_check_period(64, 0);
    gc_make_job(16, 2, 3, 2);
    gc_run();
    gc_check_period(16, 1);
endtask

// Tile commands follow each other every K + 49 cycles. allow_subjob: the first command
// of a later sub-job may wait for its ROW section (the loader takes it only after the
// release of the previous sub-job).
task automatic gc_check_period(input int k, input bit allow_subjob);
    int per_sub = gc_mt * gc_nt;
    if (gc_cmd_cycles.size() != gc_batch * per_sub)
        tb_error($sformatf("%0d tile commands, expected %0d", gc_cmd_cycles.size(), gc_batch * per_sub));
    for (int n = 1; n < gc_cmd_cycles.size(); n++) begin
        int d = gc_cmd_cycles[n] - gc_cmd_cycles[n-1];
        if (allow_subjob && n % per_sub == 0) continue;
        if (d != k + 49)
            tb_error($sformatf("tile command %0d taken %0d cycles after the previous, expected %0d",
                               n, d, k + 49));
    end
    $display("gc_timing_test: K = %0d, %0d tiles, period %0d, job %0d cycles", k,
             gc_cmd_cycles.size(), k + 49, gc_cycles);
endtask
