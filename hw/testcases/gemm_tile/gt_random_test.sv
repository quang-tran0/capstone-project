// GT2, GT5, GT6: random tiles (K = 0 .. 64, realistic and any fields) with random
// in_valid and out_ready gaps and random gaps between commands.
// +NUM_ITEMS=<tiles>, default 40.
task automatic gt_random_test();
    gt_tile_t t;
    int num_items = tb_plusarg_int("NUM_ITEMS", 40);
    gt_reset();
    for (int n = 0; n < num_items; n++) begin
        gt_random_tile(t, (n % 10 == 9) ? 0 : $urandom_range(1, 64), n % 3 != 2);
        gt_tiles.push_back(t);
    end
    gt_run(70, 70, $urandom_range(0, 3));
endtask
