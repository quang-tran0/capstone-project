// array_drain helpers. Requirements DR1-DR7: docs/hw/array_drain.md.
//
// Reference model: when a start is accepted (start = 1 at an edge where busy
// was 0) the model snapshots acc_in and queues its ROWS rows. Every output
// handshake (out_valid and out_ready at an edge) pops the front row and must
// match out_data / out_row / out_last. busy must equal "some queued row is not
// yet in the output register": size - out_valid > 0. Outputs must hold while
// out_valid = 1 and out_ready = 0.
// Inputs change on the falling edge; outputs are checked 1 ns after the rising edge.

typedef struct {
    logic signed [ACC_WIDTH-1:0] data [DR_COLS];
    int                          row;
    bit                          last;
} drain_row_t;

drain_row_t drain_queue [$];
int         drain_rows_out;      // rows handed out since the last reset

task automatic drain_check_busy(input string when_text);
    int not_loaded = drain_queue.size() - (drain_out_valid === 1'b1 ? 1 : 0);
    if (drain_busy !== (not_loaded > 0))
        tb_error($sformatf("%s: busy=%b, %0d queued rows not yet loaded", when_text,
                           drain_busy, not_loaded));
    if (drain_out_valid === 1'b1 && drain_queue.size() == 0)
        tb_error($sformatf("%s: out_valid with no row expected", when_text));
    if (drain_out_valid !== 1'b0 && drain_out_valid !== 1'b1)
        tb_error($sformatf("%s: out_valid is %b", when_text, drain_out_valid));
endtask

function automatic logic signed [ACC_WIDTH-1:0] drain_random_acc();
    return $signed($urandom());
endfunction

// New random accumulator contents (only while the drain is idle: DR3).
task automatic drain_fill_random();
    foreach (drain_acc_in[i, j]) drain_acc_in[i][j] = drain_random_acc();
endtask

// One clock cycle.
task automatic drain_cycle(input bit start, input bit ready, input bit reset_n = 1);
    bit                          busy_q, valid_q, last_q;
    logic signed [ACC_WIDTH-1:0] data_q [DR_COLS];
    int                          row_q;
    drain_row_t                  expected, entry;
    string                       when_text;

    @(negedge clk);
    drain_rst_n     = reset_n;
    drain_start     = start;
    drain_out_ready = ready;
    #1;
    busy_q  = drain_busy;
    valid_q = drain_out_valid;
    data_q  = drain_out_data;
    row_q   = drain_out_row;
    last_q  = drain_out_last;

    @(posedge clk);
    if (!reset_n) begin
        drain_queue.delete();
    end
    else begin
        // Output handshake at this edge.
        if (valid_q && ready) begin
            expected = drain_queue.pop_front();
            drain_rows_out++;
            if (row_q != expected.row || last_q != expected.last)
                tb_error($sformatf("row %0d: got out_row=%0d out_last=%b expected last=%b",
                                   expected.row, row_q, last_q, expected.last));
            for (int j = 0; j < DR_COLS; j++)
                if (data_q[j] !== expected.data[j])
                    tb_error($sformatf("row %0d col %0d: got %0d expected %0d",
                                       expected.row, j, data_q[j], expected.data[j]));
        end
        // Start accepted only when idle (DR6).
        if (start && !busy_q)
            for (int i = 0; i < DR_ROWS; i++) begin
                entry.data = drain_acc_in[i];
                entry.row  = i;
                entry.last = (i == DR_ROWS - 1);
                drain_queue.push_back(entry);
            end
    end

    #1;
    if (!reset_n) begin
        if (drain_busy !== 1'b0 || drain_out_valid !== 1'b0)
            tb_error($sformatf("reset: busy=%b out_valid=%b", drain_busy, drain_out_valid));
    end
    else begin
        when_text = start ? "start" : "cycle";     // xsim 2025.1 crashes on a string ternary
        drain_check_busy(when_text);              // passed straight to a string argument
        // Back-pressure: a pending row must not change (DR4).
        if (valid_q && !ready) begin
            if (drain_out_valid !== 1'b1 || drain_out_row != row_q || drain_out_last != last_q)
                tb_error("back-pressure: out_valid/out_row/out_last changed");
            for (int j = 0; j < DR_COLS; j++)
                if (drain_out_data[j] !== data_q[j])
                    tb_error($sformatf("back-pressure: col %0d changed", j));
        end
    end
endtask

task automatic drain_reset();
    drain_rows_out = 0;
    drain_cycle(0, 0, 0);
endtask

// Run until the queue is empty, with out_ready = 1 (or random when random_ready).
task automatic drain_flush(input bit random_ready = 0);
    int guard = 0;
    while (drain_queue.size() != 0 || drain_busy) begin
        drain_cycle(0, random_ready ? $urandom_range(0, 1) : 1);
        if (++guard > 100 * DR_ROWS) begin
            tb_error("drain does not finish");
            return;
        end
    end
endtask
