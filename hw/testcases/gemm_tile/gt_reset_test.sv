// GT1: reset in the middle of a tile (array streaming and drain/rescale busy) returns
// to idle: no result row comes out, and the next tile is correct.
task automatic gt_reset_test();
    gt_tile_t t;
    gt_reset();
    gt_random_tile(t, 40);
    gt_tiles.push_back(t);
    fork
        gt_run(100, 0);                      // results never taken
    join_none
    repeat (60) @(posedge clk);              // tile streamed, drain stalled by out_ready = 0
    disable fork;
    gt_reset();
    repeat (40) begin
        @(posedge clk); #1;
        if (gt_out_valid !== 1'b0) tb_error("result row after reset");
    end
    gt_random_tile(t, 20);
    gt_tiles.push_back(t);
    gt_run();
endtask
