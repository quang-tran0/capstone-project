// GT3, GT4: with in_valid = 1 and out_ready = 1, back-to-back tiles are taken every
// K + 49 cycles, and the first result row of a tile is valid K + 41 cycles after
// its command: clear 1 + K beats + 30 flush + drain start 1 + row 0 into the drain
// register 2 + 7 rescale stages.
task automatic gt_timing_test();
    gt_tile_t t;
    int k = 24, expected_period = k + 49;
    gt_reset();
    repeat (4) begin
        gt_random_tile(t, k);
        gt_tiles.push_back(t);
    end
    gt_run();
    for (int i = 1; i < gt_cmd_cycles.size(); i++)
        if (gt_cmd_cycles[i] - gt_cmd_cycles[i-1] != expected_period)
            tb_error($sformatf("tile %0d taken %0d cycles after tile %0d, expected %0d", i,
                               gt_cmd_cycles[i] - gt_cmd_cycles[i-1], i - 1, expected_period));
    if (gt_first_out_cycle - gt_cmd_cycles[0] != k + 41)
        tb_error($sformatf("first row %0d cycles after the command, expected %0d",
                           gt_first_out_cycle - gt_cmd_cycles[0], k + 41));
    $display("  period %0d cycles for K = %0d, first row after %0d cycles",
             gt_cmd_cycles[1] - gt_cmd_cycles[0], k, gt_first_out_cycle - gt_cmd_cycles[0]);
endtask
