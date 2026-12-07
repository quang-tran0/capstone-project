// systolic_array helpers. PE requirements R1-R9: docs/hw/pe.md. The reference
// is an ordinary matrix multiply, independent of the PE/mesh wiring.
// Inputs change on the falling edge; outputs are checked 1 ns after the rising edge.

localparam int SA_MAX_K = 1536;  // MiniLM FFN dense2

integer             sa_matrix_a [SA_ROWS][SA_MAX_K];
integer             sa_matrix_b [SA_MAX_K][SA_COLS];
logic signed [31:0] sa_expected [SA_ROWS][SA_COLS];
logic signed [31:0] sa_snapshot [SA_ROWS][SA_COLS];

function automatic integer sa_random_int8();
    return int'($urandom_range(0, 255)) - 128;
endfunction

task automatic sa_check_result(input string label_text);
    for (int i = 0; i < SA_ROWS; i++)
        for (int j = 0; j < SA_COLS; j++)
            if (sa_acc_out[i][j] !== sa_expected[i][j])
                tb_error($sformatf("%s C[%0d,%0d]: got %0d expected %0d",
                                   label_text, i, j, sa_acc_out[i][j], sa_expected[i][j]));
endtask

task automatic sa_set_expected(input logic signed [31:0] value);
    for (int i = 0; i < SA_ROWS; i++)
        for (int j = 0; j < SA_COLS; j++) sa_expected[i][j] = value;
endtask

// Invalid lanes carry garbage on purpose: valid, not data, gates the MAC.
task automatic sa_idle_inputs();
    sa_step_en = 0;
    sa_a_valid_in = '0;
    sa_b_valid_in = '0;
    for (int i = 0; i < SA_ROWS; i++) sa_a_in[i] = 8'(sa_random_int8());
    for (int j = 0; j < SA_COLS; j++) sa_b_in[j] = 8'(sa_random_int8());
endtask

task automatic sa_reset();
    @(negedge clk);
    sa_rst_n = 0;
    sa_acc_clear = 0;
    sa_idle_inputs();
    sa_set_expected(0);
    @(posedge clk); #1;
    sa_check_result("reset");
    @(negedge clk);
    sa_rst_n = 1;
endtask

// Start a new tile with acc_clear only (no reset): R6.
task automatic sa_clear();
    @(negedge clk);
    sa_acc_clear = 1;
    sa_idle_inputs();
    sa_set_expected(0);
    @(posedge clk); #1;
    sa_check_result("acc_clear");
    @(negedge clk);
    sa_acc_clear = 0;
endtask

// Fill sa_matrix_a/b (k_count deep) for a mode:
//   0 = zeros, 1 = identity B, 2 = symmetric INT8 extremes (+-127, the codes
//   the model uses), 3 = random including -128, 4 = random with paired A/B
//   bubbles, 5 = random with A-only bubbles, 6 = random with B-only bubbles.
task automatic sa_fill_matrices(input int k_count, mode);
    for (int i = 0; i < SA_ROWS; i++)
        for (int n = 0; n < k_count; n++)
            case (mode)
                0: sa_matrix_a[i][n] = 0;
                1: sa_matrix_a[i][n] = (i*7 + n*3) % 31 - 15;
                2: sa_matrix_a[i][n] = (i % 2) ? 127 : -127;
                default: sa_matrix_a[i][n] = sa_random_int8();
            endcase
    for (int n = 0; n < k_count; n++)
        for (int j = 0; j < SA_COLS; j++)
            case (mode)
                0: sa_matrix_b[n][j] = 0;
                1: sa_matrix_b[n][j] = (n == j) ? 1 : 0;
                2: sa_matrix_b[n][j] = (j % 2) ? -127 : 127;
                default: sa_matrix_b[n][j] = sa_random_int8();
            endcase
endtask

// Bubbles: the lane is invalid but still carries (non-zero) data, so only the
// valid bit can stop that product. A-only and B-only bubbles check that each
// valid gates the MAC on its own.
function automatic bit sa_a_bubble(input int mode, i, k);
    return (mode == 4 && k % 4 == 1) || (mode == 5 && (i + k) % 3 == 0);
endfunction

function automatic bit sa_b_bubble(input int mode, j, k);
    return (mode == 4 && k % 4 == 1) || (mode == 6 && (j + k) % 3 == 0);
endfunction

// Stream the skewed tile through the array and check C = A * B.
// stalls = 1 inserts 2-cycle stalls (inputs held, nothing may change: R3, R5).
// use_reset = 0 starts the tile with acc_clear, keeping the previous tile's
// sums until then, so a disconnected clear is caught.
task automatic sa_run_matrix(input int k_count, mode, input bit stalls, use_reset);
    int k;
    if (use_reset) sa_reset();
    else sa_clear();
    sa_fill_matrices(k_count, mode);

    for (int i = 0; i < SA_ROWS; i++)
        for (int j = 0; j < SA_COLS; j++) begin
            sa_expected[i][j] = 0;
            for (int n = 0; n < k_count; n++)
                if (!sa_a_bubble(mode, i, n) && !sa_b_bubble(mode, j, n))
                    sa_expected[i][j] = sa_expected[i][j] + sa_matrix_a[i][n]*sa_matrix_b[n][j];
        end

    // t counts ENABLED steps. At t = k+i+j, A[i,k] meets B[k,j].
    for (int t = 0; t < k_count + SA_ROWS + SA_COLS - 2; t++) begin
        @(negedge clk);
        for (int i = 0; i < SA_ROWS; i++) begin
            k = t - i;
            sa_a_valid_in[i] = (k >= 0 && k < k_count);
            sa_a_in[i] = sa_a_valid_in[i] ? 8'(sa_matrix_a[i][k]) : 8'(sa_random_int8());
            if (sa_a_bubble(mode, i, k)) sa_a_valid_in[i] = 0;
        end
        for (int j = 0; j < SA_COLS; j++) begin
            k = t - j;
            sa_b_valid_in[j] = (k >= 0 && k < k_count);
            sa_b_in[j] = sa_b_valid_in[j] ? 8'(sa_matrix_b[k][j]) : 8'(sa_random_int8());
            if (sa_b_bubble(mode, j, k)) sa_b_valid_in[j] = 0;
        end
        if (stalls && t % 5 == 2) begin
            sa_step_en = 0;
            for (int i = 0; i < SA_ROWS; i++)
                for (int j = 0; j < SA_COLS; j++) sa_snapshot[i][j] = sa_acc_out[i][j];
            repeat (2) begin
                @(posedge clk); #1;
                for (int i = 0; i < SA_ROWS; i++)
                    for (int j = 0; j < SA_COLS; j++)
                        if (sa_acc_out[i][j] !== sa_snapshot[i][j])
                            tb_error($sformatf("stall changed C[%0d,%0d]", i, j));
                @(negedge clk);
            end
        end
        sa_step_en = 1;
        @(posedge clk); #1;
    end
    sa_check_result("matrix multiply");
    @(negedge clk);
    sa_idle_inputs();
    $display("  checked %0dx%0d K=%0d mode=%0d stalls=%0b start=%s",
             SA_ROWS, SA_COLS, k_count, mode, stalls, use_reset ? "reset" : "clear");
endtask
