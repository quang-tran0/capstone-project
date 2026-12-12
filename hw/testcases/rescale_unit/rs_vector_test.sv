// RS2, RS7: real MiniLM elements of every job type (Q, K, V, score, context,
// attention dense, FFN1, FFN2) exported by model/golden/check_gemm_job.py.
// The NumPy result in the file must equal both the SV model and the RTL.
// +RS_VECTORS=<file>, default ../testcases/rescale_unit/vectors/rescale_vectors.txt
task automatic rs_vector_test();
    string path = "../testcases/rescale_unit/vectors/rescale_vectors.txt";
    string line;
    int fd, n = 0, fields;
    logic [31:0] acc, bias, c;
    logic [19:0] m_row;
    logic [7:0]  s_row, m_col, n_col;
    logic [3:0]  ovf;
    rs_elem_t   e;
    rs_result_t model;
    void'($value$plusargs("RS_VECTORS=%s", path));
    fd = $fopen(path, "r");
    if (fd == 0) begin
        tb_error($sformatf("cannot open %s", path));
        return;
    end
    rs_reset();
    while ($fgets(line, fd)) begin
        if (line.len() < 8 || line.substr(0, 1) == "//") continue;
        fields = $sscanf(line, "%h %h %h %h %h %h %h %h", acc, m_row, s_row, m_col, n_col,
                         bias, c, ovf);
        if (fields != 8) begin
            tb_error($sformatf("bad vector line: %s", line));
            continue;
        end
        e = rs_elem($signed(acc), m_row, $signed(s_row[6:0]), m_col[6:0], n_col[4:0],
                    $signed(bias), n);
        model = rs_model(e);
        if (model.c !== $signed(c) || model.overflow !== ovf[0])
            tb_error($sformatf("vector %0d: NumPy %0d/%0d, SV model %0d/%0d", n, $signed(c),
                               ovf[0], model.c, model.overflow));
        rs_stim.push_back(e);
        n++;
    end
    $fclose(fd);
    if (n == 0) tb_error("no vectors read");
    rs_run(90, 90);
    $display("  checked %0d NumPy vectors", rs_received);
endtask
