// T16 with real data: each of the 16 MiniLM tiles exported by model/golden/check_gemm_job.py
// --export-tiles (Q, K, V, score, context, attention dense, FFN1, FFN2; K from 14 to 1536)
// runs as a job of one tile through tpu_top. Every result equals NumPy, bit for bit.
// +GT_VECTORS=<file>, default ../testcases/gemm_tile/vectors/gemm_tile_vectors.txt
task automatic top_vector_test();
    string path = "../testcases/gemm_tile/vectors/gemm_tile_vectors.txt";
    void'($value$plusargs("GT_VECTORS=%s", path));
    top_reset();
    gt_tiles.delete();
    gt_read_vectors(path);
    if (gt_tiles.size() == 0) begin tb_error("no tiles read"); return; end
    foreach (gt_tiles[n]) begin
        top_tile_job(gt_tiles[n]);
        top_run(85, 85);
    end
    $display("  checked %0d NumPy tiles as jobs", gt_tiles.size());
endtask
