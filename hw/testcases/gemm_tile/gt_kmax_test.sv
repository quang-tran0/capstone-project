// GT8: K = 1536 (FFN2) with extreme codes, the largest accumulator of a job
// (|acc| <= 1536 * 128^2 < 2^25), unit and real scales.
task automatic gt_kmax_test();
    gt_tile_t t;
    gt_reset();
    gt_random_tile(t, GT_K_MAX);
    for (int k = 0; k < GT_K_MAX; k++)
        for (int i = 0; i < GT_N; i++) begin
            t.a[k][i] = (i % 2) ? -128 : 127;
            t.b[k][i] = (i % 3 == 0) ? -128 : ((i % 3 == 1) ? 127 : -127);
        end
    for (int i = 0; i < GT_N; i++) begin
        t.m_row[i] = 1; t.s_row[i] = 16; t.m_col[i] = 1; t.n_col[i] = 0; t.bias[i] = 0;
    end
    gt_compute_expected(t);
    gt_tiles.push_back(t);
    gt_random_tile(t, GT_K_MAX);
    gt_tiles.push_back(t);
    gt_run(90, 90);
endtask
