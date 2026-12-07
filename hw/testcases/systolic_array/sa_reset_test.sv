// R1, R7 on the whole mesh: reset during an active tile clears every sum AND
// the internal valid pipeline; the array works normally afterwards.
task automatic sa_reset_test();
    sa_reset();

    // Unfinished tile: valid data flows for a few steps.
    @(negedge clk);
    sa_step_en = 1;
    sa_a_valid_in = '1;
    sa_b_valid_in = '1;
    for (int i = 0; i < SA_ROWS; i++) sa_a_in[i] = -2;
    for (int j = 0; j < SA_COLS; j++) sa_b_in[j] = 3;
    repeat (3) @(posedge clk);

    // Reset with clear released.
    @(negedge clk);
    sa_rst_n = 0;
    sa_idle_inputs();
    sa_set_expected(0);
    @(posedge clk); #1;
    sa_check_result("reset wins during active tile");

    // Flush invalid data: reset must have cleared the valid bits, not just sums.
    @(negedge clk);
    sa_rst_n = 1;
    sa_step_en = 1;
    repeat (SA_ROWS + SA_COLS) begin
        @(posedge clk); #1;
        sa_check_result("reset cleared valid pipeline");
    end
    sa_run_matrix(19, 3, 1, 0);
endtask
