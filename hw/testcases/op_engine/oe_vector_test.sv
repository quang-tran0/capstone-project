// QU2, SM2, SM5, LN2, GE2: rows exported by model/numpy/export_ops.py from the golden
// functions (quantize, softmax_fixed + reciprocal_fixed, IntLayerNorm.normalize,
// gelu_fixed). The NumPy result must equal both the SV model and the RTL.
// +OE_VECTORS=<dir>, default ../testcases/ops/vectors (hw/testcases/ops/vectors).
task automatic oe_vector_test();
    string dir = "../testcases/ops/vectors";
    void'($value$plusargs("OE_VECTORS=%s", dir));
    oe_reset();
    oe_vector_gelu({dir, "/gelu_vectors.txt"});
    oe_vector_quant({dir, "/quant_vectors.txt"});
    oe_vector_softmax({dir, "/softmax_vectors.txt"});
    oe_vector_layernorm({dir, "/layernorm_vectors.txt"});
endtask

task automatic oe_open(input string path, output int fd);
    string header;
    fd = $fopen(path, "r");
    if (fd == 0) tb_error($sformatf("cannot open %s", path));
    else void'($fgets(header, fd));                 // comment line
endtask

task automatic oe_read_words(input int fd, input int n, ref longint v []);
    logic [31:0] w;
    v = new[n];
    foreach (v[i]) begin
        void'($fscanf(fd, "%h", w));
        v[i] = longint'($signed(w));
    end
endtask

task automatic oe_vector_gelu(input string path);
    int fd, n = 0;
    logic [31:0] x, y;
    longint xs [$], ys [$];
    longint row [];
    oe_open(path, fd);
    if (fd == 0) return;
    while ($fscanf(fd, "%h %h", x, y) == 2) begin
        xs.push_back(longint'($signed(x)));
        ys.push_back(longint'($signed(y)));
        if (oe_gelu_model(x) !== y)
            tb_error($sformatf("SV model: gelu(%h) = %h, NumPy %h", x, oe_gelu_model(x), y));
    end
    $fclose(fd);
    // rows of 64 elements; NumPy results as the expected output
    for (int base = 0; base < xs.size(); base += 64 * 4) begin
        int rows = 0;
        oe_clear_job();
        for (int r = base; r < xs.size() && r < base + 64 * 4; r += 64) begin
            int len = (xs.size() - r < 64) ? xs.size() - r : 64;
            if (len < 64) break;
            row = new[64];
            foreach (row[i]) row[i] = xs[r + i];
            oe_push_row(row);
            for (int k = 0; k < 16; k++)
                oe_expect_beat({32'(ys[r+4*k+3]), 32'(ys[r+4*k+2]), 32'(ys[r+4*k+1]),
                                32'(ys[r+4*k])}, '1);
            rows++;
            n += 64;
        end
        if (rows == 0) break;
        oe_stream[oe_stream.size() - 1].last = 1;
        oe_expect[oe_expect.size() - 1].last = 1;
        oe_run(OE_GELU, 64, rows, 80, 80);
    end
    $display("  gelu: %0d of %0d NumPy elements through the RTL", n, xs.size());
endtask

task automatic oe_vector_quant(input string path);
    int fd, len, m, n, rows = 0, sm, sn;
    longint x [];
    logic [7:0] c [];
    logic signed [7:0] mc [];
    logic [31:0] trl [4];
    oe_open(path, fd);
    if (fd == 0) return;
    while ($fscanf(fd, "%d %d %d", len, m, n) == 3) begin
        oe_read_words(fd, len, x);
        c = new[len];
        foreach (c[i]) void'($fscanf(fd, "%h", c[i]));
        if (oe_quant_model(x, mc, sm, sn) || sm != m || sn != n)
            tb_error($sformatf("SV model: quant row %0d scale %0d %0d, NumPy %0d %0d", rows,
                               sm, sn, m, n));
        foreach (c[i]) if (mc[i] !== c[i])
            tb_error($sformatf("SV model: quant row %0d code %0d = %h, NumPy %h", rows, i,
                               mc[i], c[i]));
        oe_clear_job();
        trl = '{32'(m), 32'(n), 0, 0};
        oe_push_row(x);
        oe_expect_codes(c, trl, 0);
        oe_stream[oe_stream.size() - 1].last = 1;
        oe_expect[oe_expect.size() - 1].last = 1;
        oe_run(OE_QUANT, len, 1, 90, 90);
        rows++;
    end
    $fclose(fd);
    $display("  quant: %0d NumPy rows", rows);
endtask

task automatic oe_vector_softmax(input string path);
    int fd, len, m, n, rows = 0, sm, sn;
    longint total, st;
    longint x [];
    logic [7:0] c [], mc [];
    logic [31:0] trl [4];
    oe_open(path, fd);
    if (fd == 0) return;
    while ($fscanf(fd, "%d %d %d %d", len, total, m, n) == 4) begin
        oe_read_words(fd, len, x);
        c = new[len];
        foreach (c[i]) void'($fscanf(fd, "%h", c[i]));
        oe_softmax_model(x, mc, st, sm, sn);
        if (st != total || sm != m || sn != n)
            tb_error($sformatf("SV model: softmax row %0d E %0d m %0d n %0d, NumPy %0d %0d %0d",
                               rows, st, sm, sn, total, m, n));
        foreach (c[i]) if (mc[i] !== c[i])
            tb_error($sformatf("SV model: softmax row %0d code %0d = %h, NumPy %h", rows, i,
                               mc[i], c[i]));
        oe_clear_job();
        trl = '{32'(total), 32'(m), 32'(n), 0};
        oe_push_row(x);
        oe_expect_codes(c, trl, 0);
        oe_stream[oe_stream.size() - 1].last = 1;
        oe_expect[oe_expect.size() - 1].last = 1;
        oe_run(OE_SOFTMAX, len, 1, 90, 90);
        rows++;
    end
    $fclose(fd);
    $display("  softmax: %0d NumPy rows", rows);
endtask

task automatic oe_vector_layernorm(input string path);
    int fd, len, nrows, sets = 0;
    longint gamma [], beta [], x [], y [];
    logic signed [31:0] my [], ey [];
    oe_open(path, fd);
    if (fd == 0) return;
    while ($fscanf(fd, "%d %d", len, nrows) == 2) begin
        oe_read_words(fd, len, gamma);
        oe_read_words(fd, len, beta);
        oe_clear_job();
        oe_add_ln_params(gamma, beta);
        for (int r = 0; r < nrows; r++) begin
            oe_read_words(fd, len, x);
            oe_read_words(fd, len, y);
            if (oe_layernorm_model(x, gamma, beta, my))
                tb_error($sformatf("SV model: layernorm set %0d row %0d overflows", sets, r));
            ey = new[len];
            foreach (y[i]) begin
                ey[i] = 32'(y[i]);
                if (my[i] !== ey[i])
                    tb_error($sformatf("SV model: layernorm set %0d row %0d out %0d = %0d, NumPy %0d",
                                       sets, r, i, my[i], ey[i]));
            end
            oe_push_row(x);
            oe_expect_words(ey, 0);
        end
        oe_stream[oe_stream.size() - 1].last = 1;
        oe_expect[oe_expect.size() - 1].last = 1;
        oe_run(OE_LN, len, nrows, 90, 90);
        sets++;
    end
    $fclose(fd);
    $display("  layernorm: %0d NumPy parameter sets", sets);
endtask
