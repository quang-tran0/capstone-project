// gemm_tile helpers. Requirements GT1-GT8: docs/draft, section "GEMM Tile".
//
// A test fills gt_tiles with tiles (operand beats, fields, expected result) and calls
// gt_run, which drives the three interfaces cycle by cycle: tile commands in order,
// the K beats of each tile after its command was taken (in_valid with a random gap),
// and out_ready (random). Every result row must come out in order: rows 0..N-1 of
// each tile, out_last on row N-1, data and overflow as expected. The expected
// result is Eq. 3.1: a plain matrix product followed by rs_model (rescale tests), or
// the NumPy result read from a vector file.
// Inputs change on the falling edge; outputs are sampled 1 ns after it.

typedef struct {
    string                   kind;
    int                      k;
    logic        [19:0]      m_row [GT_N];
    logic signed [6:0]       s_row [GT_N];
    logic        [6:0]       m_col [GT_N];
    logic        [4:0]       n_col [GT_N];
    logic signed [31:0]      bias  [GT_N];
    logic signed [7:0]       a [][GT_N];       // beat k, lane i = A[i][k]
    logic signed [7:0]       b [][GT_N];       // beat k, lane j = B[k][j]
    logic signed [31:0]      c   [GT_N][GT_N];
    bit                      ovf [GT_N][GT_N];
} gt_tile_t;

typedef struct {
    int                 tile;
    int                 row;
    logic signed [31:0] c   [GT_N];
    bit                 ovf [GT_N];
} gt_row_t;

gt_tile_t gt_tiles [$];
gt_row_t  gt_expect [$];
int       gt_rows_out;

// Expected result of a tile: acc = A * B, then Eq. 3.1 per element (rs_model).
task automatic gt_compute_expected(ref gt_tile_t t);
    rs_elem_t   e;
    rs_result_t r;
    longint     acc;
    for (int i = 0; i < GT_N; i++)
        for (int j = 0; j < GT_N; j++) begin
            acc = 0;
            for (int k = 0; k < t.k; k++) acc += longint'(t.a[k][i]) * longint'(t.b[k][j]);
            e = rs_elem(acc, t.m_row[i], t.s_row[i], t.m_col[j], t.n_col[j], t.bias[j]);
            r = rs_model(e);
            t.c[i][j]   = r.c;
            t.ovf[i][j] = r.overflow;
        end
endtask

function automatic logic signed [7:0] gt_random_code();
    return 8'($urandom_range(0, 255));          // -128 .. 127
endfunction

// Random tile. realistic = 1: fields in the ranges of real jobs (few overflows);
// 0: any field value.
task automatic gt_random_tile(output gt_tile_t t, input int k, input bit realistic = 1);
    t.kind = "random";
    t.k = k;
    for (int i = 0; i < GT_N; i++) begin
        if (realistic) begin
            t.m_row[i] = $urandom_range(64, 127);
            t.s_row[i] = $urandom_range(0, 8) - 9;            // n_x - 16 for n_x in 7..15
            t.m_col[i] = $urandom_range(64, 127);
            t.n_col[i] = $urandom_range(11, 18);
            t.bias[i]  = $signed($urandom()) >>> 12;
        end
        else begin
            t.m_row[i] = $urandom();
            t.s_row[i] = $urandom_range(0, 77) - 16 - 15;     // s mostly in range
            t.m_col[i] = $urandom();
            t.n_col[i] = $urandom_range(0, 31);
            t.bias[i]  = $signed($urandom());
        end
    end
    t.a = new[k];
    t.b = new[k];
    for (int s = 0; s < k; s++)
        for (int i = 0; i < GT_N; i++) begin
            t.a[s][i] = gt_random_code();
            t.b[s][i] = gt_random_code();
        end
    gt_compute_expected(t);
endtask

task automatic gt_reset();
    gt_tiles.delete();
    gt_expect.delete();
    gt_rows_out = 0;
    @(negedge clk);
    gt_rst_n = 0; gt_cmd_valid = 0; gt_in_valid = 0; gt_out_ready = 1;
    @(posedge clk); #1;
    if (gt_out_valid !== 1'b0 || gt_busy !== 1'b0 || gt_cmd_ready !== 1'b1)
        tb_error($sformatf("reset: out_valid=%b busy=%b cmd_ready=%b", gt_out_valid, gt_busy,
                           gt_cmd_ready));
    @(negedge clk);
    gt_rst_n = 1;
endtask

task automatic gt_check_row(input gt_row_t exp, input logic signed [31:0] data [GT_N],
                            input logic [GT_N-1:0] ovf, input int row, input bit last);
    if (row != exp.row || last != (exp.row == GT_N - 1))
        tb_error($sformatf("tile %0d: out_row=%0d out_last=%b, expected row %0d",
                           exp.tile, row, last, exp.row));
    for (int j = 0; j < GT_N; j++) begin
        if (ovf[j] !== exp.ovf[j])
            tb_error($sformatf("tile %0d C[%0d][%0d]: overflow=%b expected %b", exp.tile,
                               exp.row, j, ovf[j], exp.ovf[j]));
        else if (!exp.ovf[j] && data[j] !== exp.c[j])
            tb_error($sformatf("tile %0d (%s) C[%0d][%0d]: got %0d expected %0d", exp.tile,
                               gt_tiles[exp.tile].kind, exp.row, j, data[j], exp.c[j]));
    end
endtask

// Drive every tile of gt_tiles and check every result row, then empty gt_tiles
// (gt_rows_out counts the rows of this call).
// valid_pct / ready_pct: probability (%) of in_valid / out_ready in a cycle.
// cmd_gap: cycles to wait before offering each command (0 = back to back).
// Returns the cycles at which each command was taken in gt_cmd_cycles.
int gt_cmd_cycles [$];
int gt_first_out_cycle;

task automatic gt_run(input int valid_pct = 100, input int ready_pct = 100, input int cmd_gap = 0);
    int cmd_i = 0, beat_tile = 0, beat_k = 0, cycle = 0, wait_left = cmd_gap;
    int total_rows = GT_N * gt_tiles.size();
    bit cmd_take, beat_take, out_take, last_q;
    int row_q;
    logic signed [31:0] data_q [GT_N];
    logic [GT_N-1:0]    ovf_q;
    gt_row_t exp;

    gt_rows_out = 0;
    gt_expect.delete();
    gt_cmd_cycles.delete();
    gt_first_out_cycle = -1;
    while (gt_rows_out < total_rows) begin
        @(negedge clk);
        // command of tile cmd_i
        gt_cmd_valid = (cmd_i < gt_tiles.size()) && (wait_left == 0);
        if (cmd_i < gt_tiles.size()) begin
            gt_cmd_k = gt_tiles[cmd_i].k;
            for (int i = 0; i < GT_N; i++) begin
                gt_cmd_m_row[i] = gt_tiles[cmd_i].m_row[i];
                gt_cmd_s_row[i] = gt_tiles[cmd_i].s_row[i];
                gt_cmd_m_col[i] = gt_tiles[cmd_i].m_col[i];
                gt_cmd_n_col[i] = gt_tiles[cmd_i].n_col[i];
                gt_cmd_bias[i]  = gt_tiles[cmd_i].bias[i];
            end
        end
        // skip tiles without beats
        while (beat_tile < cmd_i && beat_k >= gt_tiles[beat_tile].k) begin
            beat_tile++;
            beat_k = 0;
        end
        // beat k of the oldest tile whose command was taken
        gt_in_valid = (beat_tile < cmd_i) && ($urandom_range(1, 100) <= valid_pct);
        if (gt_in_valid)
            for (int i = 0; i < GT_N; i++) begin
                gt_in_a[i] = gt_tiles[beat_tile].a[beat_k][i];
                gt_in_b[i] = gt_tiles[beat_tile].b[beat_k][i];
            end
        else
            for (int i = 0; i < GT_N; i++) begin    // garbage while idle
                gt_in_a[i] = gt_random_code();
                gt_in_b[i] = gt_random_code();
            end
        gt_out_ready = ($urandom_range(1, 100) <= ready_pct);

        #1;
        cmd_take  = gt_cmd_valid && gt_cmd_ready;
        beat_take = gt_in_valid && gt_in_ready;
        out_take  = gt_out_valid && gt_out_ready;
        data_q = gt_out_data;
        ovf_q  = gt_out_overflow;
        row_q  = gt_out_row;
        last_q = gt_out_last;
        if (gt_first_out_cycle < 0 && gt_out_valid) gt_first_out_cycle = cycle;

        @(posedge clk);
        if (cmd_take) begin
            for (int i = 0; i < GT_N; i++) begin
                exp.tile = cmd_i;
                exp.row  = i;
                for (int j = 0; j < GT_N; j++) begin
                    exp.c[j]   = gt_tiles[cmd_i].c[i][j];
                    exp.ovf[j] = gt_tiles[cmd_i].ovf[i][j];
                end
                gt_expect.push_back(exp);
            end
            gt_cmd_cycles.push_back(cycle);
            cmd_i++;
            wait_left = cmd_gap;
        end
        else if (wait_left > 0) wait_left--;
        if (beat_take) beat_k++;
        if (out_take) begin
            if (gt_expect.size() == 0) tb_error("result row with no tile expected");
            else gt_check_row(gt_expect.pop_front(), data_q, ovf_q, row_q, last_q);
            gt_rows_out++;
        end
        if (++cycle > 200000 + 4 * total_rows * 1600) begin
            tb_error($sformatf("gemm_tile does not finish: %0d of %0d rows", gt_rows_out,
                               total_rows));
            return;
        end
    end
    // every command, beat and row of this call has been exchanged
    if (cmd_i != gt_tiles.size()) tb_error("not every tile command was taken");
    gt_tiles.delete();
endtask

// Read NumPy tiles written by model/numpy/check_gemm_job.py --export-tiles.
task automatic gt_read_vectors(input string path);
    int fd, n = 0, ka = 0, kb = 0, rr = 0, cc = 0, ee = 0;
    string line, full, tag, kind;
    gt_tile_t t;
    logic [31:0] w [GT_N + 1];
    fd = $fopen(path, "r");
    if (fd == 0) begin
        tb_error($sformatf("cannot open %s", path));
        return;
    end
    while ($fgets(line, fd)) begin
        if (line.len() < 2 || line.substr(0, 1) == "//") continue;
        full = line;
        tag  = line.substr(0, 0);
        line = line.substr(2, line.len() - 1);
        case (tag)
            "T": begin
                int k, rows, cols;
                if (n > 0) gt_tiles.push_back(t);
                if ($sscanf(full, "TILE %s %d %d %d", kind, k, rows, cols) != 4)
                    tb_error($sformatf("bad tile header: %s", full));
                t.kind = kind; t.k = k;
                t.a = new[k]; t.b = new[k];
                ka = 0; kb = 0; rr = 0; cc = 0; ee = 0;
                n++;
            end
            "R": begin
                void'($sscanf(line, "%h %h", w[0], w[1]));
                t.m_row[rr] = w[0]; t.s_row[rr] = w[1][6:0]; rr++;
            end
            "C": begin
                void'($sscanf(line, "%h %h %h", w[0], w[1], w[2]));
                t.m_col[cc] = w[0]; t.n_col[cc] = w[1]; t.bias[cc] = w[2]; cc++;
            end
            "A", "B": begin
                for (int i = 0; i < GT_N; i++)
                    void'($sscanf(line.substr(3 * i, 3 * i + 1), "%h", w[i]));
                for (int i = 0; i < GT_N; i++)
                    if (tag == "A") t.a[ka][i] = w[i][7:0];
                    else            t.b[kb][i] = w[i][7:0];
                if (tag == "A") ka++; else kb++;
            end
            "E": begin
                for (int j = 0; j < GT_N; j++)
                    void'($sscanf(line.substr(9 * j, 9 * j + 7), "%h", w[j]));
                void'($sscanf(line.substr(9 * GT_N, line.len() - 1), "%h", w[GT_N]));
                for (int j = 0; j < GT_N; j++) begin
                    t.c[ee][j]   = w[j];
                    t.ovf[ee][j] = w[GT_N][j];
                end
                ee++;
            end
            default: tb_error($sformatf("bad vector line: %s", line));
        endcase
    end
    if (n > 0) gt_tiles.push_back(t);
    $fclose(fd);
endtask
