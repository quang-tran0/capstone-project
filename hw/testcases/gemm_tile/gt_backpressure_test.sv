// GT6, GT7: long back-pressure on the result rows. The drain of a tile waits until
// the previous row has left the drain, so the fields of a row are never replaced
// while it is still in the rescale units; streaming of the next tile continues.
task automatic gt_backpressure_test();
    gt_tile_t t;
    gt_reset();
    repeat (6) begin
        gt_random_tile(t, $urandom_range(1, 8));       // short tiles: drain-bound
        gt_tiles.push_back(t);
    end
    gt_run(100, 8);
    repeat (6) begin
        gt_random_tile(t, $urandom_range(1, 40));
        gt_tiles.push_back(t);
    end
    gt_run(50, 30);
    // Very short tiles and very rare out_ready: the next tile reaches its drain while
    // row N-1 of the previous one still waits in the drain register (fields differ).
    repeat (5) begin
        gt_random_tile(t, 1);
        gt_tiles.push_back(t);
    end
    gt_run(100, 2);
endtask
