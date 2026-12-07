// A small M x N x K tile (at most 4 x 4 x 4) in the top-left corner of the
// array; unused rows and columns receive invalid inputs and must stay at 0.
// Values: A[i,k] = 4i + k + 1, B[k,j] = 16 - (4k + j), as in the 4 x 4 demo.
task automatic sa_partial_tile_test();
    int m = (SA_ROWS < 4) ? SA_ROWS : 4;
    int n = (SA_COLS < 4) ? SA_COLS : 4;
    int k_count = 4;
    sa_reset();
    for (int i = 0; i < SA_ROWS; i++)
        for (int j = 0; j < SA_COLS; j++) begin
            sa_expected[i][j] = 0;
            if (i < m && j < n)
                for (int k = 0; k < k_count; k++)
                    sa_expected[i][j] += (4*i + k + 1) * (16 - (4*k + j));
        end

    for (int t = 0; t < k_count + m + n - 2; t++) begin
        @(negedge clk);
        sa_step_en = 1;
        for (int i = 0; i < SA_ROWS; i++) begin
            sa_a_valid_in[i] = (i < m && t >= i && t - i < k_count);
            sa_a_in[i] = sa_a_valid_in[i] ? 8'(4*i + (t - i) + 1) : 8'(sa_random_int8());
        end
        for (int j = 0; j < SA_COLS; j++) begin
            sa_b_valid_in[j] = (j < n && t >= j && t - j < k_count);
            sa_b_in[j] = sa_b_valid_in[j] ? 8'(16 - (4*(t - j) + j)) : 8'(sa_random_int8());
        end
    end
    @(negedge clk);
    sa_idle_inputs();
    @(posedge clk); #1;
    sa_check_result("partial tile");

    $display("  C = A * B (%0dx%0d corner):", m, n);
    for (int i = 0; i < m; i++) begin
        for (int j = 0; j < n; j++) $write("%6d ", sa_acc_out[i][j]);
        $write("\n");
    end
endtask
