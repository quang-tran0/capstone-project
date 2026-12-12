// GT2: real MiniLM tiles of every job type (Q, K, V, score, context, attention dense,
// FFN1, FFN2), exported by model/golden/check_gemm_job.py --export-tiles. The NumPy
// result in the file must equal both the SV model and the RTL, bit for bit.
// +GT_VECTORS=<file>, default ../testcases/gemm_tile/vectors/gemm_tile_vectors.txt
task automatic gt_vector_test();
    string path = "../testcases/gemm_tile/vectors/gemm_tile_vectors.txt";
    gt_tile_t model;
    int       tiles;
    void'($value$plusargs("GT_VECTORS=%s", path));
    gt_reset();
    gt_read_vectors(path);
    if (gt_tiles.size() == 0) begin
        tb_error("no tiles read");
        return;
    end
    foreach (gt_tiles[n]) begin                  // NumPy == SV model
        model = gt_tiles[n];
        gt_compute_expected(model);
        for (int i = 0; i < GT_N; i++)
            for (int j = 0; j < GT_N; j++)
                if (model.c[i][j] !== gt_tiles[n].c[i][j] || model.ovf[i][j] != gt_tiles[n].ovf[i][j])
                    tb_error($sformatf("tile %0d (%s) C[%0d][%0d]: NumPy %0d, SV model %0d", n,
                                       gt_tiles[n].kind, i, j, gt_tiles[n].c[i][j], model.c[i][j]));
    end
    tiles = gt_tiles.size();
    gt_run(85, 85);
    $display("  checked %0d NumPy tiles, %0d rows", tiles, gt_rows_out);
endtask
