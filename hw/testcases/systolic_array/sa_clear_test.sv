// R6 on the whole mesh: clear during a stall clears every PE; clear in the
// same cycle as a valid MAC discards that product but forwarding continues.
task automatic sa_clear_test();
    sa_reset();
    sa_run_matrix(8, 3, 0, 0);

    // Clear during a stall.
    @(negedge clk);
    sa_acc_clear = 1;
    sa_step_en = 0;
    sa_set_expected(0);
    @(posedge clk); #1;
    sa_check_result("clear while stalled");

    // Flush the mesh with invalid data so every internal valid is 0.
    @(negedge clk);
    sa_acc_clear = 0;
    sa_step_en = 1;
    repeat (SA_ROWS + SA_COLS) begin
        @(posedge clk); #1;
        sa_check_result("flush with invalid data");
    end

    // Clear wins over a valid MAC.
    @(negedge clk);
    sa_acc_clear = 1;
    sa_step_en = 1;
    sa_a_valid_in = '1;
    sa_b_valid_in = '1;
    for (int i = 0; i < SA_ROWS; i++) sa_a_in[i] = -2;
    for (int j = 0; j < SA_COLS; j++) sa_b_in[j] = 3;
    @(posedge clk); #1;
    sa_check_result("clear wins over MAC");

    // Next step: A is valid in columns 0 (edge) and 1 (forwarded during the
    // clear cycle), B in rows 0 and 1, so exactly PE[0..1][0..1] MAC.
    @(negedge clk);
    sa_acc_clear = 0;
    for (int i = 0; i < SA_ROWS; i++)
        for (int j = 0; j < SA_COLS; j++)
            sa_expected[i][j] = (i <= 1 && j <= 1) ? -6 : 0;
    @(posedge clk); #1;
    sa_check_result("forwarding continues through clear");
    @(negedge clk);
    sa_idle_inputs();
endtask
