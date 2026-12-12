// rescale_unit helpers. Requirements RS1-RS7: docs/draft, section "Rescale Unit".
//
// Reference model: Eq. 3.1 computed with 128-bit arithmetic (rs_model), independent
// of the RTL pipeline. Every element accepted at the input (in_valid and in_ready
// at an edge) is queued with its expected result; every output handshake pops the
// queue and must match out_data (when no overflow is expected), out_overflow and
// out_tag. Outputs must hold while out_valid = 1 and out_ready = 0.
// Inputs change on the falling edge; outputs are checked 1 ns after the rising edge.

localparam int RS_LATENCY = 7;

typedef struct {
    logic signed [31:0]      acc;
    logic        [19:0]      m_row;
    logic signed [6:0]       s_row;
    logic        [6:0]       m_col;
    logic        [4:0]       n_col;
    logic signed [31:0]      bias;
    logic [RS_TAG_WIDTH-1:0] tag;
} rs_elem_t;

typedef struct {
    logic signed [31:0]      c;
    bit                      overflow;
    logic [RS_TAG_WIDTH-1:0] tag;
} rs_result_t;

rs_elem_t   rs_stim [$];        // elements still to be sent
rs_result_t rs_expect [$];      // accepted, not yet out
int         rs_sent, rs_received;

// Eq. 3.1. overflow: C outside 32 bits, acc outside 26 bits or s outside [-16, 61].
function automatic rs_result_t rs_model(input rs_elem_t e);
    rs_result_t r;
    logic signed [127:0] product, q, c;
    int s;
    product = 128'(e.acc) * $signed({1'b0, 128'(e.m_row) * 128'(e.m_col)});
    s = int'(e.s_row) + int'(e.n_col);
    if (s > 0) q = (product + (128'sd1 <<< (s - 1))) >>> s;
    else       q = product <<< (-s);
    c = q + 128'(e.bias);
    r.c = c[31:0];
    r.overflow = (c > 128'sd2147483647) || (c < -128'sd2147483648)
                 || (e.acc > 32'sd33554431) || (e.acc < -32'sd33554432)
                 || s < -16 || s > 61;
    r.tag = e.tag;
    return r;
endfunction

function automatic logic signed [31:0] rs_random32();
    return $signed($urandom());
endfunction

// Random element. Shift s in [-16, 61] (out of range with 1/50), acc within 26 bits
// (out of range with 1/50), any m_row, m_col, bias.
function automatic rs_elem_t rs_random_elem();
    rs_elem_t e;
    int s;
    e.m_row = $urandom();
    e.m_col = $urandom();
    e.n_col = $urandom();
    s = ($urandom_range(0, 49) == 0) ? $urandom_range(0, 158) - 64 : $urandom_range(0, 77) - 16;
    s = s - int'(e.n_col);
    if (s > 63) s = 63;
    if (s < -64) s = -64;
    e.s_row = s;
    case ($urandom_range(0, 3))
        0: e.acc = $signed(32'($urandom_range(0, 511))) - 256;                 // small
        1: e.acc = ($urandom_range(0, 49) == 0) ? rs_random32()                // any
                                                : (rs_random32() >>> 6);       // 26 bits
        default: e.acc = (rs_random32() >>> ($urandom_range(6, 31)));          // any size
    endcase
    e.bias = ($urandom_range(0, 1)) ? rs_random32() : (rs_random32() >>> 12);
    e.tag  = $urandom();
    return e;
endfunction

task automatic rs_check_result(input string when_text, input rs_result_t got, input rs_result_t exp);
    if (got.overflow !== exp.overflow)
        tb_error($sformatf("%s: overflow=%b expected %b (tag %0d)", when_text, got.overflow,
                           exp.overflow, exp.tag));
    if (!exp.overflow && got.c !== exp.c)
        tb_error($sformatf("%s: out_data=%0d expected %0d (tag %0d)", when_text, got.c, exp.c,
                           exp.tag));
    if (got.tag !== exp.tag)
        tb_error($sformatf("%s: out_tag=%0d expected %0d", when_text, got.tag, exp.tag));
endtask

// One clock cycle. send: offer the head of rs_stim (if any); ready: out_ready.
task automatic rs_cycle(input bit send, input bit ready, input bit reset_n = 1);
    bit         accepted, taken, valid_q;
    rs_result_t got_q, exp;
    rs_elem_t   e;

    @(negedge clk);
    rs_rst_n     = reset_n;
    rs_out_ready = ready;
    rs_in_valid  = send && rs_stim.size() != 0;
    if (rs_in_valid) begin
        e = rs_stim[0];
        {rs_acc, rs_m_row, rs_s_row, rs_m_col, rs_n_col, rs_bias, rs_in_tag} =
            {e.acc, e.m_row, e.s_row, e.m_col, e.n_col, e.bias, e.tag};
    end
    else begin                             // garbage on an idle input
        {rs_acc, rs_bias} = {rs_random32(), rs_random32()};
        rs_m_row = $urandom(); rs_in_tag = $urandom();
    end
    #1;
    accepted = rs_in_valid && rs_in_ready;
    taken    = rs_out_valid && ready;
    valid_q  = rs_out_valid;
    got_q    = '{c: rs_out_data, overflow: rs_out_overflow, tag: rs_out_tag};

    @(posedge clk);
    if (!reset_n) begin
        rs_expect.delete();
    end
    else begin
        if (taken) begin
            if (rs_expect.size() == 0) tb_error("output with no element expected");
            else begin
                exp = rs_expect.pop_front();
                rs_check_result("output", got_q, exp);
                rs_received++;
            end
        end
        if (accepted) begin
            rs_expect.push_back(rs_model(rs_stim.pop_front()));
            rs_sent++;
        end
    end

    #1;
    if (!reset_n) begin
        if (rs_out_valid !== 1'b0) tb_error("reset: out_valid not 0");
    end
    else if (valid_q && !ready) begin      // back-pressure: the output holds (RS5)
        if (rs_out_valid !== 1'b1 || rs_out_data !== got_q.c ||
            rs_out_overflow !== got_q.overflow || rs_out_tag !== got_q.tag)
            tb_error("back-pressure: output changed");
    end
    if (rs_expect.size() > RS_LATENCY)
        tb_error($sformatf("%0d elements in flight, pipeline holds %0d", rs_expect.size(),
                           RS_LATENCY));
endtask

task automatic rs_reset();
    rs_expect.delete();
    rs_sent = 0;
    rs_received = 0;
    rs_cycle(0, 1, 0);
endtask

// Send everything in rs_stim and wait for every result. valid_pct / ready_pct:
// probability (in %) that in_valid / out_ready is 1 in a cycle.
task automatic rs_run(input int valid_pct = 100, input int ready_pct = 100);
    int guard = 0;
    while (rs_stim.size() != 0 || rs_expect.size() != 0) begin
        rs_cycle($urandom_range(1, 100) <= valid_pct, $urandom_range(1, 100) <= ready_pct);
        if (++guard > 1000 + 100 * (rs_sent + rs_stim.size())) begin
            tb_error("rescale_unit does not finish");
            return;
        end
    end
endtask

// Directed element.
function automatic rs_elem_t rs_elem(input longint acc, input int m_row, input int s_row,
                                     input int m_col, input int n_col, input longint bias,
                                     input int tag = 0);
    rs_elem_t e;
    e.acc = acc; e.m_row = m_row; e.s_row = s_row; e.m_col = m_col; e.n_col = n_col;
    e.bias = bias; e.tag = tag;
    return e;
endfunction
