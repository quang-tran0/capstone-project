// GT2: directed tile. A = identity (K = N), unit scales (m = 1, s = 0), so
// C[i][j] = B[i][j] + bias[j]: every element shows where the operands met.
task automatic gt_identity_test();
    gt_tile_t t;
    gt_reset();
    t.kind = "identity";
    t.k = GT_N;
    t.a = new[GT_N];
    t.b = new[GT_N];
    for (int i = 0; i < GT_N; i++) begin
        t.m_row[i] = 1; t.s_row[i] = 0; t.m_col[i] = 1; t.n_col[i] = 0;
        t.bias[i] = 1000 * i;
    end
    for (int k = 0; k < GT_N; k++)
        for (int i = 0; i < GT_N; i++) begin
            t.a[k][i] = (i == k) ? 1 : 0;
            t.b[k][i] = 8'(k * GT_N + i - 128);
        end
    gt_compute_expected(t);
    for (int i = 0; i < GT_N; i++)
        for (int j = 0; j < GT_N; j++)
            if (t.c[i][j] != 32'(i * GT_N + j - 128 + 1000 * j))
                tb_error("identity expectation wrong");
    gt_tiles.push_back(t);
    gt_run();
endtask
