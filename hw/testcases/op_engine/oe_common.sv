// op_engine helpers. Requirements OE1-OE7, QU1-QU6, SM1-SM6, LN1-LN7, GE1-GE4, RB1-RB6:
// docs/hw/op_engine.md (test T20).
//
// Reference models (oe_*_model) follow the golden model formulas with 64-bit integers,
// independently of the RTL pipelines; only the ROM contents come from ops_lut_pkg, which is
// generated from the golden model. oe_vector_test also checks these models against the
// NumPy results exported by model/numpy/export_ops.py.
//
// A job is built in oe_stream (input beats) and oe_expect (output beats, with a don't-care
// mask for rows whose result is not specified). oe_run starts it, sends the stream with
// random tvalid, takes the output with random m_tready and checks every beat and tlast,
// then done, busy, overflow and proto_err. Padding lanes of the input carry random values,
// which the operators must ignore. Inputs change on the falling edge; outputs are sampled
// 1 ns after it.

localparam logic [2:0] OE_QUANT = 3'd1, OE_LN = 3'd2, OE_SOFTMAX = 3'd3, OE_GELU = 3'd4;

typedef struct { logic [127:0] data; bit last; } oe_beat_t;
typedef struct { logic [127:0] data; logic [127:0] care; bit last; } oe_exp_t;

oe_beat_t oe_stream [$];
oe_exp_t  oe_expect [$];
bit       oe_any_ovf;
int       oe_cycles;                      // cycles from start to done of the last run

function automatic string oe_op_name(input logic [2:0] op);
    case (op)
        OE_QUANT:   return "QUANT";
        OE_LN:      return "LAYERNORM";
        OE_SOFTMAX: return "SOFTMAX";
        OE_GELU:    return "GELU";
        default:    return "?";
    endcase
endfunction

// ---------------- arithmetic of the golden model ----------------
function automatic longint oe_rshift(input longint v, input int s);
    if (s > 0) return (v + (longint'(1) <<< (s - 1))) >>> s;
    return v <<< (-s);
endfunction

function automatic longint oe_floor_shift(input longint v, input int s);
    if (s > 0) return v >>> s;
    return v <<< (-s);
endfunction

function automatic int oe_bitlen(input longint v);       // v >= 0
    int n = 0;
    while (v != 0) begin
        v = v >> 1;
        n++;
    end
    return n;
endfunction

function automatic longint oe_clip(input longint v, input longint lo, input longint hi);
    return (v < lo) ? lo : (v > hi) ? hi : v;
endfunction

// ---------------- models ----------------
function automatic logic signed [31:0] oe_gelu_model(input logic signed [31:0] x);
    longint a;
    a = oe_clip(oe_rshift(longint'(x), 10) + 512, 0, 1023);
    return 32'(oe_rshift(longint'(x) * longint'(ops_lut_pkg::phi_rom(10'(a))), 15));
endfunction

// quantize: returns 1 when no scale fits (codes, m, n not specified)
function automatic bit oe_quant_model(input longint x [], output logic signed [7:0] codes [],
                                      output int m, output int n);
    longint peak = 0, scaled, recip;
    int degree = -1;
    foreach (x[i]) peak = ((x[i] < 0 ? -x[i] : x[i]) > peak) ? (x[i] < 0 ? -x[i] : x[i]) : peak;
    scaled = peak * 132105;
    for (int k = 0; k < 32; k++)
        if (scaled <= (longint'(127) <<< (40 - k))) degree = k;
    codes = new[x.size()];
    if (degree < 0) begin
        m = 0; n = 0;
        return 1;
    end
    m = int'((scaled + (longint'(1) <<< (40 - degree)) - 1) >>> (40 - degree));
    n = degree;
    if (m == 0) begin
        m = 1; n = 31;
    end
    recip = longint'(ops_lut_pkg::recip_m_rom(7'(m)));
    foreach (x[i]) codes[i] = 8'(oe_clip(oe_rshift(x[i] * recip, 38 - n), -127, 127));
    return 0;
endfunction

// reciprocal_fixed of v * 2**-frac
function automatic void oe_recip_model(input longint v, input int frac, output int m,
                                      output int n);
    int e;
    longint u, y, err;
    e   = oe_bitlen(v) - 1;
    u   = oe_floor_shift(v, e - 16);
    y   = longint'(ops_lut_pkg::recip_rom(8'((u >>> 8) - 256)));
    err = (u * y) >>> 16;
    y   = (y * ((longint'(2) <<< 16) - err)) >>> 16;
    m   = int'(y);
    n   = e + 16 - frac;
endfunction

// rsqrt_fixed of an integer v > 0
function automatic void oe_rsqrt_model(input longint v, output int m, output int n);
    int e;
    longint u, y, y2, err;
    e   = ((oe_bitlen(v) - 1) >> 1) << 1;
    u   = oe_floor_shift(v, e - 16);
    y   = longint'(ops_lut_pkg::rsqrt_rom(10'((u >>> 8) - 256)));
    y2  = (y * y) >>> 16;
    err = (u * y2) >>> 16;
    y   = (y * ((longint'(3) <<< 16) - err)) >>> 17;
    m   = int'(y);
    n   = e / 2 + 16;
endfunction

task automatic oe_softmax_model(input longint z [], output logic [7:0] codes [],
                                output longint total, output int m, output int n);
    longint peak, t, w, e, integ, idx;
    peak  = z[0];
    foreach (z[j]) if (z[j] > peak) peak = z[j];
    codes = new[z.size()];
    total = 0;
    foreach (z[j]) begin
        t     = peak - z[j];
        w     = oe_rshift(t * 47274, 15);
        integ = w >>> 16;
        idx   = oe_rshift(w & 64'hFFFF, 8);
        e     = (integ < 16) ? (longint'(ops_lut_pkg::exp2_rom(9'(idx))) >>> integ) : 0;
        total += e;
        codes[j] = 8'(oe_rshift(e * 127, 15));
    end
    oe_recip_model(127 * total, 15, m, n);
endtask

// returns 1 when an output does not fit 32 bits
function automatic bit oe_layernorm_model(input longint x [], input longint gamma [],
                                          input longint beta [],
                                          output logic signed [31:0] y []);
    int L = x.size(), sh, m, n;
    longint sum = 0, peak = 0, q = 0, norm, o;
    longint e [];
    bit ovf = 0;
    e = new[L];
    y = new[L];
    foreach (x[i]) sum += x[i];
    foreach (x[i]) begin
        e[i] = longint'(L) * x[i] - sum;
        if ((e[i] < 0 ? -e[i] : e[i]) > peak) peak = (e[i] < 0 ? -e[i] : e[i]);
    end
    sh = oe_bitlen(peak) - 17;
    if (sh < 0) sh = 0;
    foreach (e[i]) begin
        e[i] = e[i] >>> sh;
        q += e[i] * e[i];
    end
    if (q == 0) begin
        foreach (y[i]) y[i] = 32'(beta[i]);
        return 0;
    end
    oe_rsqrt_model(q, m, n);
    foreach (y[i]) begin
        norm = oe_clip(oe_rshift(e[i] * m, n - 17), -131071, 131071);
        o    = oe_rshift(norm * gamma[i], 11) + beta[i];
        if (o > 64'sd2147483647 || o < -64'sd2147483648) ovf = 1;
        y[i] = 32'(o);
    end
    return ovf;
endfunction

// ---------------- stream builders ----------------
// rows of `len` int32 as beats of 4 lanes; padding lanes random
task automatic oe_push_row(input longint x []);
    oe_beat_t b;
    for (int k = 0; k < (x.size() + 3) / 4; k++) begin
        for (int l = 0; l < 4; l++)
            b.data[32*l +: 32] = (4*k + l < x.size()) ? 32'(x[4*k + l]) : $urandom();
        b.last = 0;
        oe_stream.push_back(b);
    end
endtask

task automatic oe_expect_beat(input logic [127:0] data, input logic [127:0] care);
    oe_exp_t e;
    e.data = data; e.care = care; e.last = 0;
    oe_expect.push_back(e);
endtask

// INT8 codes, 16 per beat, padding bytes 0; then a trailer of four int32 lanes
task automatic oe_expect_codes(input logic [7:0] codes [], input logic [31:0] trl [4],
                               input bit dont_care);
    logic [127:0] d, care;
    care = dont_care ? '0 : '1;
    for (int k = 0; k < (codes.size() + 15) / 16; k++) begin
        d = '0;
        for (int i = 0; i < 16; i++) if (16*k + i < codes.size()) d[8*i +: 8] = codes[16*k + i];
        oe_expect_beat(d, care);
    end
    oe_expect_beat({trl[3], trl[2], trl[1], trl[0]}, care);
endtask

task automatic oe_expect_words(input logic signed [31:0] w [], input bit dont_care);
    logic [127:0] d, care;
    for (int k = 0; k < (w.size() + 3) / 4; k++) begin
        d = '0;
        for (int l = 0; l < 4; l++) if (4*k + l < w.size()) d[32*l +: 32] = w[4*k + l];
        care = dont_care ? '0 : '1;
        oe_expect_beat(d, care);
    end
endtask

task automatic oe_clear_job();
    oe_stream.delete();
    oe_expect.delete();
    oe_any_ovf = 0;
endtask

task automatic oe_add_quant_row(input longint x []);
    logic signed [7:0] c [];
    logic [7:0] cu [];
    logic [31:0] trl [4];
    int m, n;
    bit ovf;
    ovf = oe_quant_model(x, c, m, n);
    cu = new[c.size()];
    foreach (c[i]) cu[i] = c[i];
    trl = '{32'(m), 32'(n), 0, 0};
    oe_push_row(x);
    oe_expect_codes(cu, trl, ovf);
    oe_any_ovf |= ovf;
endtask

task automatic oe_add_softmax_row(input longint z []);
    logic [7:0] c [];
    logic [31:0] trl [4];
    longint total;
    int m, n;
    oe_softmax_model(z, c, total, m, n);
    trl = '{32'(total), 32'(m), 32'(n), 0};
    oe_push_row(z);
    oe_expect_codes(c, trl, 0);
endtask

task automatic oe_add_gelu_row(input longint x []);
    int base;
    logic [127:0] d;
    base = oe_stream.size();
    oe_push_row(x);
    // every lane is converted, padding lanes included
    for (int k = base; k < oe_stream.size(); k++) begin
        for (int l = 0; l < 4; l++) d[32*l +: 32] = oe_gelu_model(oe_stream[k].data[32*l +: 32]);
        oe_expect_beat(d, '1);
    end
endtask

task automatic oe_add_ln_params(input longint gamma [], input longint beta []);
    oe_push_row(gamma);
    oe_push_row(beta);
endtask

task automatic oe_add_ln_row(input longint x [], input longint gamma [], input longint beta []);
    logic signed [31:0] y [];
    bit ovf;
    ovf = oe_layernorm_model(x, gamma, beta, y);
    oe_push_row(x);
    oe_expect_words(y, ovf);
    oe_any_ovf |= ovf;
endtask

// ---------------- random data ----------------
// Q.16 row with a random magnitude; sometimes constant, sometimes one outlier
function automatic void oe_random_row(ref longint x [], input int len, input int max_log2);
    longint peak;
    bit [63:0] r;
    int kind;
    x = new[len];
    peak = longint'(1) <<< $urandom_range(0, max_log2);
    kind = $urandom_range(0, 9);
    foreach (x[i]) begin
        r = {$urandom(), $urandom()};
        x[i] = longint'(r % (2 * peak + 1)) - peak;
    end
    if (kind == 0) foreach (x[i]) x[i] = 0;
    if (kind == 1) foreach (x[i]) x[i] = x[0];
    if (kind == 2) x[$urandom_range(0, len - 1)] = 3 * peak;
endfunction

function automatic int oe_random_len(input logic [2:0] op);
    case ($urandom_range(0, 3))
        0: return $urandom_range(1, 8);
        1: return (op == OE_LN) ? 384 : (op == OE_SOFTMAX) ? $urandom_range(100, 128) : 384;
        2: return (op == OE_LN) ? $urandom_range(1, 384) : $urandom_range(1, 1536);
        default: return (op == OE_SOFTMAX) ? 32 : $urandom_range(9, 64);
    endcase
endfunction

// Build a random job of `rows` rows; overflow rows only when allow_ovf.
task automatic oe_random_job(input logic [2:0] op, input int len, input int rows,
                             input bit allow_ovf = 0);
    longint x [], gamma [], beta [];
    oe_clear_job();
    if (op == OE_LN) begin
        gamma = new[len];
        beta  = new[len];
        foreach (gamma[i]) gamma[i] = longint'($urandom_range(0, 262142)) - 131071;
        foreach (beta[i])  beta[i]  = longint'($urandom_range(0, 1 << 20)) - (1 << 19);
        oe_add_ln_params(gamma, beta);
    end
    for (int r = 0; r < rows; r++) begin
        case (op)
            OE_QUANT: begin
                oe_random_row(x, len, allow_ovf ? 31 : 28);
                if (allow_ovf && $urandom_range(0, 3) == 0) x[0] = longint'(32'sh8000_0000);
                foreach (x[i]) x[i] = longint'($signed(32'(x[i])));
                oe_add_quant_row(x);
            end
            OE_SOFTMAX: begin
                oe_random_row(x, len, 24);
                if ($urandom_range(0, 5) == 0) foreach (x[i]) x[i] = longint'($signed($urandom()));
                oe_add_softmax_row(x);
            end
            OE_LN: begin
                oe_random_row(x, len, allow_ovf ? 31 : 29);
                foreach (x[i]) x[i] = longint'($signed(32'(x[i])));
                oe_add_ln_row(x, gamma, beta);
            end
            default: begin
                oe_random_row(x, len, 31);
                foreach (x[i]) x[i] = longint'($signed(32'(x[i])));
                oe_add_gelu_row(x);
            end
        endcase
    end
    oe_stream[oe_stream.size() - 1].last = 1;
    oe_expect[oe_expect.size() - 1].last = 1;
endtask

// ---------------- driver ----------------
task automatic oe_reset();
    @(negedge clk);
    oe_rst_n = 0; oe_start = 0; oe_tvalid = 0; oe_m_tready = 0; oe_tlast = 0;
    @(posedge clk); #1;
    if (oe_busy !== 1'b0 || oe_done !== 1'b0 || oe_overflow !== 1'b0 || oe_proto_err !== 1'b0 ||
        oe_tready !== 1'b0 || oe_m_tvalid !== 1'b0)
        tb_error("reset: busy, done, overflow, proto_err, s_tready or m_tvalid not 0");
    @(negedge clk);
    oe_rst_n = 1;
endtask

// Run the job in oe_stream / oe_expect. tlast_at: beat that carries s_tlast (-1: as built).
task automatic oe_run(input logic [2:0] op, input int len, input int rows,
                      input int valid_pct = 100, input int ready_pct = 100,
                      input int tlast_at = -1, input bit expect_proto = 0);
    int idx = 0, got = 0, cycle = 0, limit, dones = 0, ovfs = 0;
    bit taken_in = 0;
    oe_exp_t e;
    limit = 60 * (oe_stream.size() + oe_expect.size()) + 400 * rows + 2000;
    @(negedge clk);
    oe_op = op; oe_len = len; oe_rows = rows; oe_start = 1;
    @(negedge clk);
    oe_start = 0;
    #1;
    if (oe_busy !== 1'b1) tb_error("busy did not rise after start");
    if (oe_proto_err !== 1'b0) tb_error("proto_err not cleared by start");
    @(negedge clk);
    cycle = 1;
    while (got < oe_expect.size()) begin
        // AXI4-Stream: once raised, tvalid holds until the beat is taken
        if (!oe_tvalid || taken_in)
            oe_tvalid = (idx < oe_stream.size()) && ($urandom_range(1, 100) <= valid_pct);
        oe_tdata  = (idx < oe_stream.size()) ? oe_stream[idx].data : $urandom();
        oe_tlast  = (tlast_at < 0) ? ((idx < oe_stream.size()) ? oe_stream[idx].last : 1'b0)
                                   : (idx == tlast_at);
        oe_m_tready = ($urandom_range(1, 100) <= ready_pct);
        #1;
        taken_in = oe_tvalid && oe_tready;
        if (taken_in) idx++;
        if (oe_m_tvalid && oe_m_tready) begin
            e = oe_expect[got];
            if (((oe_m_tdata ^ e.data) & e.care) !== '0 || oe_m_tlast !== e.last)
                tb_error($sformatf("%s len %0d: beat %0d: %h tlast %b, expected %h %b",
                                   oe_op_name(op), len, got, oe_m_tdata, oe_m_tlast, e.data,
                                   e.last));
            got++;
        end
        else if (oe_m_tvalid === 1'bx) tb_error("m_tvalid is X");
        @(posedge clk); #1;
        if (oe_done)     dones++;
        if (oe_overflow) ovfs++;
        @(negedge clk);
        cycle++;
        if (cycle > limit) begin
            tb_error($sformatf("%s len %0d rows %0d stuck: %0d of %0d beats in, %0d of %0d out",
                               oe_op_name(op), len, rows, idx, oe_stream.size(), got,
                               oe_expect.size()));
            break;
        end
    end
    oe_tvalid = 0; oe_m_tready = 0;
    oe_cycles = cycle;
    repeat (2) begin
        @(posedge clk); #1;
        if (oe_done) dones++;
        if (oe_overflow) ovfs++;
    end
    if (idx != oe_stream.size())
        tb_error($sformatf("%0d of %0d input beats taken", idx, oe_stream.size()));
    if (oe_tready !== 1'b0) tb_error("s_tready still 1 after the job");
    if (oe_busy !== 1'b0) tb_error("busy still 1 after the last beat");
    if (oe_m_tvalid !== 1'b0) tb_error("beat left after the last one");
    if (dones != 1) tb_error($sformatf("%0d done pulses, expected 1", dones));
    if ((ovfs != 0) !== oe_any_ovf)
        tb_error($sformatf("%0d overflow pulses, overflow expected: %b", ovfs, oe_any_ovf));
    if (oe_proto_err !== expect_proto)
        tb_error($sformatf("proto_err = %b, expected %b", oe_proto_err, expect_proto));
endtask
