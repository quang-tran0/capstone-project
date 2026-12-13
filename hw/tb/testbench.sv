`timescale 1ns/1ps

// Common testbench. It only instantiates the blocks under test and runs ONE
// test, selected at run time with +TESTNAME=<name>. All test code lives in
// hw/testcases/ and is compiled into this module through test_factory.sv, so
// a test drives the signals below directly.
//
// Blocks not used by the running test stay in reset with idle inputs.
//
// Run-time options:
//   +TESTNAME=<name>   test to run (list: hw/testcases/test_factory.sv)
//   +NUM_ITEMS=<n>     length of random tests (each test has its own default)
//   +MAX_ERRORS=<n>    stop after n errors (default 10)
//   +TIMEOUT_NS=<n>    watchdog (default 1e9 ns)
//   -g<PARAM>=<value>  block size, e.g. -gSA_ROWS=3 -gSA_COLS=5 -gFIFO_DEPTH=8
module testbench;
    // ---------------- Block sizes ----------------
    // PE and array tests use INT8 operands and a 32-bit accumulator
    // (docs/hw/pe.md), so these widths are fixed.
    localparam int A_WIDTH   = 8;
    localparam int B_WIDTH   = 8;
    localparam int ACC_WIDTH = 32;

    parameter int FIFO_DATA_WIDTH = 256;
    parameter int FIFO_DEPTH      = 2;
    localparam int FIFO_LEVEL_WIDTH = (FIFO_DEPTH > 1) ? $clog2(FIFO_DEPTH + 1) : 1;

    parameter int SA_ROWS = 16;
    parameter int SA_COLS = 16;

    parameter int SKEW_LANES = 16;
    parameter int SKEW_WIDTH = 8;

    parameter int DR_ROWS = 16;
    parameter int DR_COLS = 16;
    localparam int DR_ROW_W = (DR_ROWS > 1) ? $clog2(DR_ROWS) : 1;

    // ---------------- Clock ----------------
    logic clk = 0;
    always #5 clk = ~clk;

    // ---------------- pe ----------------
    logic                        pe_rst_n = 0, pe_step_en = 0, pe_acc_clear = 0;
    logic signed [A_WIDTH-1:0]   pe_a_in = 0;
    logic signed [B_WIDTH-1:0]   pe_b_in = 0;
    logic                        pe_a_valid_in = 0, pe_b_valid_in = 0;
    logic signed [A_WIDTH-1:0]   pe_a_out;
    logic signed [B_WIDTH-1:0]   pe_b_out;
    logic                        pe_a_valid_out, pe_b_valid_out;
    logic signed [ACC_WIDTH-1:0] pe_acc_out;

    pe #(
        .A_WIDTH(A_WIDTH), .B_WIDTH(B_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) u_pe (
        .clk(clk), .rst_n(pe_rst_n), .step_en(pe_step_en), .acc_clear(pe_acc_clear),
        .a_in(pe_a_in), .a_valid_in(pe_a_valid_in),
        .b_in(pe_b_in), .b_valid_in(pe_b_valid_in),
        .a_out(pe_a_out), .a_valid_out(pe_a_valid_out),
        .b_out(pe_b_out), .b_valid_out(pe_b_valid_out),
        .acc_out(pe_acc_out)
    );

    // ---------------- sync_fifo ----------------
    logic                        fifo_rst_n = 0, fifo_wr_en = 0, fifo_rd_en = 0;
    logic [FIFO_DATA_WIDTH-1:0]  fifo_wr_data = '0;
    wire  [FIFO_DATA_WIDTH-1:0]  fifo_rd_data;
    wire                         fifo_full, fifo_empty;
    wire  [FIFO_LEVEL_WIDTH-1:0] fifo_level;

    sync_fifo #(
        .DATA_WIDTH(FIFO_DATA_WIDTH), .DEPTH(FIFO_DEPTH)
    ) u_sync_fifo (
        .clk(clk), .rst_n(fifo_rst_n),
        .wr_en(fifo_wr_en), .wr_data(fifo_wr_data),
        .rd_en(fifo_rd_en), .rd_data(fifo_rd_data),
        .full(fifo_full), .empty(fifo_empty), .level(fifo_level)
    );

    // ---------------- systolic_array ----------------
    logic                         sa_rst_n = 0, sa_step_en = 0, sa_acc_clear = 0;
    logic signed [A_WIDTH-1:0]    sa_a_in [SA_ROWS];
    logic signed [B_WIDTH-1:0]    sa_b_in [SA_COLS];
    logic [SA_ROWS-1:0]           sa_a_valid_in = '0;
    logic [SA_COLS-1:0]           sa_b_valid_in = '0;
    wire  signed [ACC_WIDTH-1:0]  sa_acc_out [SA_ROWS][SA_COLS];

    initial begin
        foreach (sa_a_in[i]) sa_a_in[i] = 0;
        foreach (sa_b_in[j]) sa_b_in[j] = 0;
    end

    systolic_array #(
        .ROWS(SA_ROWS), .COLS(SA_COLS),
        .A_WIDTH(A_WIDTH), .B_WIDTH(B_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) u_systolic_array (
        .clk(clk), .rst_n(sa_rst_n), .step_en(sa_step_en), .acc_clear(sa_acc_clear),
        .a_in(sa_a_in), .b_in(sa_b_in),
        .a_valid_in(sa_a_valid_in), .b_valid_in(sa_b_valid_in),
        .acc_out(sa_acc_out)
    );

    // ---------------- skew_buffer ----------------
    logic                    skew_rst_n = 0, skew_step_en = 0;
    logic [SKEW_WIDTH-1:0]   skew_in_data [SKEW_LANES];
    logic [SKEW_LANES-1:0]   skew_in_valid = '0;
    wire  [SKEW_WIDTH-1:0]   skew_out_data [SKEW_LANES];
    wire  [SKEW_LANES-1:0]   skew_out_valid;

    initial foreach (skew_in_data[i]) skew_in_data[i] = '0;

    skew_buffer #(
        .LANES(SKEW_LANES), .WIDTH(SKEW_WIDTH)
    ) u_skew_buffer (
        .clk(clk), .rst_n(skew_rst_n), .step_en(skew_step_en),
        .in_data(skew_in_data), .in_valid(skew_in_valid),
        .out_data(skew_out_data), .out_valid(skew_out_valid)
    );

    // ---------------- array_drain ----------------
    logic                        drain_rst_n = 0, drain_start = 0, drain_out_ready = 0;
    logic signed [ACC_WIDTH-1:0] drain_acc_in [DR_ROWS][DR_COLS];
    wire                         drain_busy, drain_out_valid, drain_out_last;
    wire  signed [ACC_WIDTH-1:0] drain_out_data [DR_COLS];
    wire  [DR_ROW_W-1:0]         drain_out_row;

    initial foreach (drain_acc_in[i, j]) drain_acc_in[i][j] = '0;

    array_drain #(
        .ROWS(DR_ROWS), .COLS(DR_COLS), .ACC_WIDTH(ACC_WIDTH)
    ) u_array_drain (
        .clk(clk), .rst_n(drain_rst_n),
        .start(drain_start), .busy(drain_busy), .acc_in(drain_acc_in),
        .out_valid(drain_out_valid), .out_ready(drain_out_ready),
        .out_data(drain_out_data), .out_row(drain_out_row), .out_last(drain_out_last)
    );

    // ---------------- rescale_unit ----------------
    localparam int RS_TAG_WIDTH = 8;
    logic                    rs_rst_n = 0, rs_in_valid = 0, rs_out_ready = 0;
    logic signed [31:0]      rs_acc = 0, rs_bias = 0;
    logic        [19:0]      rs_m_row = 0;
    logic signed [6:0]       rs_s_row = 0;
    logic        [6:0]       rs_m_col = 0;
    logic        [4:0]       rs_n_col = 0;
    logic [RS_TAG_WIDTH-1:0] rs_in_tag = 0;
    wire                     rs_in_ready, rs_out_valid, rs_out_overflow;
    wire  signed [31:0]      rs_out_data;
    wire  [RS_TAG_WIDTH-1:0] rs_out_tag;

    rescale_unit #(
        .TAG_WIDTH(RS_TAG_WIDTH)
    ) u_rescale_unit (
        .clk(clk), .rst_n(rs_rst_n),
        .in_valid(rs_in_valid), .in_ready(rs_in_ready),
        .acc(rs_acc), .m_row(rs_m_row), .s_row(rs_s_row), .m_col(rs_m_col),
        .n_col(rs_n_col), .bias(rs_bias), .in_tag(rs_in_tag),
        .out_valid(rs_out_valid), .out_ready(rs_out_ready), .out_data(rs_out_data),
        .out_overflow(rs_out_overflow), .out_tag(rs_out_tag)
    );

    // ---------------- gemm_tile ----------------
    localparam int GT_N     = 16;
    localparam int GT_K_MAX = 1536;
    localparam int GT_K_W   = $clog2(GT_K_MAX + 1);
    localparam int GT_ROW_W = $clog2(GT_N);
    logic                    gt_rst_n = 0, gt_cmd_valid = 0, gt_in_valid = 0, gt_out_ready = 0;
    logic [GT_K_W-1:0]       gt_cmd_k = 0;
    logic        [19:0]      gt_cmd_m_row [GT_N];
    logic signed [6:0]       gt_cmd_s_row [GT_N];
    logic        [6:0]       gt_cmd_m_col [GT_N];
    logic        [4:0]       gt_cmd_n_col [GT_N];
    logic signed [31:0]      gt_cmd_bias  [GT_N];
    logic signed [7:0]       gt_in_a [GT_N];
    logic signed [7:0]       gt_in_b [GT_N];
    wire                     gt_cmd_ready, gt_in_ready, gt_out_valid, gt_out_last, gt_busy;
    wire  signed [31:0]      gt_out_data [GT_N];
    wire  [GT_N-1:0]         gt_out_overflow;
    wire  [GT_ROW_W-1:0]     gt_out_row;

    initial for (int i = 0; i < GT_N; i++) begin
        gt_cmd_m_row[i] = 0; gt_cmd_s_row[i] = 0; gt_cmd_m_col[i] = 0;
        gt_cmd_n_col[i] = 0; gt_cmd_bias[i] = 0; gt_in_a[i] = 0; gt_in_b[i] = 0;
    end

    gemm_tile #(
        .N(GT_N), .K_MAX(GT_K_MAX)
    ) u_gemm_tile (
        .clk(clk), .rst_n(gt_rst_n),
        .cmd_valid(gt_cmd_valid), .cmd_ready(gt_cmd_ready), .cmd_k(gt_cmd_k),
        .cmd_m_row(gt_cmd_m_row), .cmd_s_row(gt_cmd_s_row), .cmd_m_col(gt_cmd_m_col),
        .cmd_n_col(gt_cmd_n_col), .cmd_bias(gt_cmd_bias),
        .in_valid(gt_in_valid), .in_ready(gt_in_ready), .in_a(gt_in_a), .in_b(gt_in_b),
        .out_valid(gt_out_valid), .out_ready(gt_out_ready), .out_data(gt_out_data),
        .out_overflow(gt_out_overflow), .out_row(gt_out_row), .out_last(gt_out_last),
        .busy(gt_busy)
    );

    // ---------------- a_buffer ----------------
    parameter int AB_DEPTH = 12288;
    localparam int AB_AW   = $clog2(AB_DEPTH);
    localparam int BUF_TAG = 8;
    logic                ab_rst_n = 0, ab_wr_en = 0, ab_req_valid = 0, ab_rd_ready = 0;
    logic [AB_AW-1:0]    ab_wr_addr = 0, ab_rd_addr = 0;
    logic [127:0]        ab_wr_data = 0;
    logic [BUF_TAG-1:0]  ab_tag_in = 0;
    wire                 ab_req_ready, ab_rd_valid;
    wire  [127:0]        ab_rd_data;
    wire  [BUF_TAG-1:0]  ab_rd_tag;

    a_buffer #(.WIDTH(128), .DEPTH(AB_DEPTH), .TAG_WIDTH(BUF_TAG)) u_a_buffer (
        .clk(clk), .rst_n(ab_rst_n),
        .wr_en(ab_wr_en), .wr_addr(ab_wr_addr), .wr_data(ab_wr_data),
        .rd_req_valid(ab_req_valid), .rd_req_ready(ab_req_ready), .rd_addr(ab_rd_addr),
        .rd_tag_in(ab_tag_in), .rd_valid(ab_rd_valid), .rd_ready(ab_rd_ready),
        .rd_data(ab_rd_data), .rd_tag(ab_rd_tag)
    );

    // ---------------- b_tile_buffer ----------------
    parameter int BT_BANK_DEPTH = 2048;
    localparam int BT_AW        = $clog2(BT_BANK_DEPTH);
    logic                bt_rst_n = 0, bt_wr_en = 0, bt_commit = 0, bt_release = 0;
    logic                bt_req_valid = 0, bt_rd_ready = 0;
    logic [BT_AW-1:0]    bt_wr_addr = 0, bt_rd_addr = 0;
    logic [127:0]        bt_wr_data = 0;
    logic [BUF_TAG-1:0]  bt_tag_in = 0;
    wire                 bt_bank_ready, bt_tile_valid, bt_req_ready, bt_rd_valid;
    wire  [127:0]        bt_rd_data;
    wire  [BUF_TAG-1:0]  bt_rd_tag;

    b_tile_buffer #(.WIDTH(128), .BANK_DEPTH(BT_BANK_DEPTH), .TAG_WIDTH(BUF_TAG)) u_b_tile_buffer (
        .clk(clk), .rst_n(bt_rst_n),
        .wr_bank_ready(bt_bank_ready), .wr_en(bt_wr_en), .wr_addr(bt_wr_addr),
        .wr_data(bt_wr_data), .wr_commit(bt_commit),
        .rd_tile_valid(bt_tile_valid), .rd_release(bt_release),
        .rd_req_valid(bt_req_valid), .rd_req_ready(bt_req_ready), .rd_addr(bt_rd_addr),
        .rd_tag_in(bt_tag_in), .rd_valid(bt_rd_valid), .rd_ready(bt_rd_ready),
        .rd_data(bt_rd_data), .rd_tag(bt_rd_tag)
    );

    // ---------------- gemm_loader ----------------
    localparam int LD_K_MAX = 1536;
    localparam int LD_MT_MAX = 8;
    logic          ld_rst_n = 0, ld_start = 0, ld_tvalid = 0, ld_tlast = 0;
    logic          ld_bank_ready = 1, ld_a_release = 0;
    logic [10:0]   ld_dim_k = 0;
    logic [3:0]    ld_dim_mt = 0, ld_dim_batch = 0;
    logic [6:0]    ld_dim_nt = 0;
    logic [127:0]  ld_tdata = 0;
    logic [2:0]    ld_row_sel = 0;
    wire           ld_busy, ld_proto_err, ld_tready, ld_a_wr_en, ld_b_wr_en, ld_b_commit, ld_a_ready;
    wire  [13:0]   ld_a_wr_addr;
    wire  [10:0]   ld_b_wr_addr;
    wire  [127:0]  ld_a_wr_data, ld_b_wr_data;
    wire  [19:0]   ld_row_m_row [16];
    wire  signed [6:0] ld_row_s_row [16];

    gemm_loader #(.K_MAX(LD_K_MAX), .MT_MAX(LD_MT_MAX)) u_gemm_loader (
        .clk(clk), .rst_n(ld_rst_n),
        .start(ld_start), .dim_k(ld_dim_k), .dim_mt(ld_dim_mt), .dim_nt(ld_dim_nt),
        .dim_batch(ld_dim_batch), .busy(ld_busy), .proto_err(ld_proto_err),
        .s_tdata(ld_tdata), .s_tvalid(ld_tvalid), .s_tready(ld_tready), .s_tlast(ld_tlast),
        .a_wr_en(ld_a_wr_en), .a_wr_addr(ld_a_wr_addr), .a_wr_data(ld_a_wr_data),
        .b_bank_ready(ld_bank_ready), .b_wr_en(ld_b_wr_en), .b_wr_addr(ld_b_wr_addr),
        .b_wr_data(ld_b_wr_data), .b_commit(ld_b_commit),
        .a_ready(ld_a_ready), .a_release(ld_a_release),
        .row_sel(ld_row_sel), .row_m_row(ld_row_m_row), .row_s_row(ld_row_s_row)
    );

    // ---------------- out_packer ----------------
    logic               op_rst_n = 0, op_start = 0, op_in_valid = 0, op_in_last = 0, op_tready = 0;
    logic [3:0]         op_dim_mt = 0, op_dim_batch = 0;
    logic [6:0]         op_dim_nt = 0;
    logic signed [31:0] op_in_data [16];
    logic [15:0]        op_in_overflow = 0;
    wire                op_busy, op_done, op_overflow, op_in_ready, op_tvalid, op_tlast;
    wire  [127:0]       op_tdata;

    initial foreach (op_in_data[j]) op_in_data[j] = 0;

    out_packer #(.N(16), .FIFO_ROWS(16)) u_out_packer (
        .clk(clk), .rst_n(op_rst_n),
        .start(op_start), .dim_mt(op_dim_mt), .dim_nt(op_dim_nt), .dim_batch(op_dim_batch),
        .busy(op_busy), .done(op_done), .overflow(op_overflow),
        .in_valid(op_in_valid), .in_ready(op_in_ready), .in_data(op_in_data),
        .in_overflow(op_in_overflow), .in_last(op_in_last),
        .m_tdata(op_tdata), .m_tvalid(op_tvalid), .m_tready(op_tready), .m_tlast(op_tlast)
    );

    // ---------------- gemm_ctrl, with the blocks it drives ----------------
    // The controller only makes sense with its neighbours, so it is tested in this
    // harness of real blocks: loader, A Buffer, B Tile Buffer, GEMM Tile, Output Packer.
    // The test drives the job, the input stream and m_tready (spec, Stream Format).
    logic          gc_rst_n = 0, gc_start = 0, gc_tvalid = 0, gc_tlast = 0, gc_tready_out = 0;
    logic [10:0]   gc_dim_k = 0;
    logic [3:0]    gc_dim_mt = 0, gc_dim_batch = 0;
    logic [6:0]    gc_dim_nt = 0;
    logic [127:0]  gc_tdata = 0;
    wire           gc_tready, gc_busy, gc_done, gc_proto_err, gc_overflow;
    wire  [127:0]  gc_m_tdata;
    wire           gc_m_tvalid, gc_m_tlast;
    wire           gc_ld_busy, gc_op_busy, gc_op_done;
    // loader <-> buffers / controller
    wire           gc_a_wr_en, gc_b_wr_en, gc_b_commit, gc_bank_ready, gc_a_ready, gc_a_release;
    wire  [13:0]   gc_a_wr_addr, gc_a_rd_addr;
    wire  [10:0]   gc_b_wr_addr, gc_b_rd_addr;
    wire  [127:0]  gc_a_wr_data, gc_b_wr_data, gc_a_rd_data, gc_b_rd_data;
    wire  [2:0]    gc_row_sel;
    wire  [19:0]   gc_row_m [16];
    wire  signed [6:0] gc_row_s [16];
    // controller <-> buffers
    wire           gc_req_valid, gc_a_req_ready, gc_b_req_ready, gc_tag_hdr, gc_rd_ready;
    wire           gc_a_rd_valid, gc_b_rd_valid, gc_a_rd_tag, gc_b_rd_tag, gc_tile_valid, gc_b_release;
    // controller <-> tile
    wire           gc_cmd_valid, gc_cmd_ready, gc_in_valid, gc_in_ready;
    wire  [10:0]   gc_cmd_k;
    wire  [19:0]   gc_cmd_m_row [16];
    wire  signed [6:0]  gc_cmd_s_row [16];
    wire  [6:0]    gc_cmd_m_col [16];
    wire  [4:0]    gc_cmd_n_col [16];
    wire  signed [31:0] gc_cmd_bias [16];
    wire  signed [7:0]  gc_in_a [16], gc_in_b [16];
    // tile <-> packer
    wire           gc_out_valid, gc_out_ready, gc_out_last, gc_tile_busy;
    wire  signed [31:0] gc_out_data [16];
    wire  [15:0]   gc_out_ovf;
    wire  [3:0]    gc_out_row;

    for (genvar i = 0; i < 16; i++) begin : gc_lanes
        assign gc_in_a[i] = gc_a_rd_data[8*i +: 8];
        assign gc_in_b[i] = gc_b_rd_data[8*i +: 8];
    end

    gemm_loader #(.K_MAX(1536), .MT_MAX(8)) u_gc_loader (
        .clk(clk), .rst_n(gc_rst_n),
        .start(gc_start), .dim_k(gc_dim_k), .dim_mt(gc_dim_mt), .dim_nt(gc_dim_nt),
        .dim_batch(gc_dim_batch), .busy(gc_ld_busy), .proto_err(gc_proto_err),
        .s_tdata(gc_tdata), .s_tvalid(gc_tvalid), .s_tready(gc_tready), .s_tlast(gc_tlast),
        .a_wr_en(gc_a_wr_en), .a_wr_addr(gc_a_wr_addr), .a_wr_data(gc_a_wr_data),
        .b_bank_ready(gc_bank_ready), .b_wr_en(gc_b_wr_en), .b_wr_addr(gc_b_wr_addr),
        .b_wr_data(gc_b_wr_data), .b_commit(gc_b_commit),
        .a_ready(gc_a_ready), .a_release(gc_a_release),
        .row_sel(gc_row_sel), .row_m_row(gc_row_m), .row_s_row(gc_row_s)
    );

    a_buffer #(.WIDTH(128), .DEPTH(12288), .TAG_WIDTH(1)) u_gc_abuf (
        .clk(clk), .rst_n(gc_rst_n),
        .wr_en(gc_a_wr_en), .wr_addr(gc_a_wr_addr), .wr_data(gc_a_wr_data),
        .rd_req_valid(gc_req_valid), .rd_req_ready(gc_a_req_ready), .rd_addr(gc_a_rd_addr),
        .rd_tag_in(gc_tag_hdr), .rd_valid(gc_a_rd_valid), .rd_ready(gc_rd_ready),
        .rd_data(gc_a_rd_data), .rd_tag(gc_a_rd_tag)
    );

    b_tile_buffer #(.WIDTH(128), .BANK_DEPTH(2048), .TAG_WIDTH(1)) u_gc_bbuf (
        .clk(clk), .rst_n(gc_rst_n),
        .wr_bank_ready(gc_bank_ready), .wr_en(gc_b_wr_en), .wr_addr(gc_b_wr_addr),
        .wr_data(gc_b_wr_data), .wr_commit(gc_b_commit),
        .rd_tile_valid(gc_tile_valid), .rd_release(gc_b_release),
        .rd_req_valid(gc_req_valid), .rd_req_ready(gc_b_req_ready), .rd_addr(gc_b_rd_addr),
        .rd_tag_in(gc_tag_hdr), .rd_valid(gc_b_rd_valid), .rd_ready(gc_rd_ready),
        .rd_data(gc_b_rd_data), .rd_tag(gc_b_rd_tag)
    );

    gemm_ctrl #(.K_MAX(1536), .MT_MAX(8)) u_gemm_ctrl (
        .clk(clk), .rst_n(gc_rst_n),
        .start(gc_start), .dim_k(gc_dim_k), .dim_mt(gc_dim_mt), .dim_nt(gc_dim_nt),
        .dim_batch(gc_dim_batch), .busy(gc_busy), .done(gc_done), .out_done(gc_op_done),
        .a_ready(gc_a_ready), .a_release(gc_a_release), .row_sel(gc_row_sel),
        .row_m_row(gc_row_m), .row_s_row(gc_row_s),
        .rd_req_valid(gc_req_valid), .a_rd_req_ready(gc_a_req_ready),
        .b_rd_req_ready(gc_b_req_ready), .a_rd_addr(gc_a_rd_addr), .b_rd_addr(gc_b_rd_addr),
        .rd_tag_hdr(gc_tag_hdr), .b_rd_valid(gc_b_rd_valid), .b_rd_data(gc_b_rd_data),
        .b_rd_tag_hdr(gc_b_rd_tag), .rd_ready(gc_rd_ready),
        .b_tile_valid(gc_tile_valid), .b_release(gc_b_release),
        .cmd_valid(gc_cmd_valid), .cmd_ready(gc_cmd_ready), .cmd_k(gc_cmd_k),
        .cmd_m_row(gc_cmd_m_row), .cmd_s_row(gc_cmd_s_row), .cmd_m_col(gc_cmd_m_col),
        .cmd_n_col(gc_cmd_n_col), .cmd_bias(gc_cmd_bias),
        .in_valid(gc_in_valid), .in_ready(gc_in_ready)
    );

    gemm_tile #(.N(16), .K_MAX(1536)) u_gc_tile (
        .clk(clk), .rst_n(gc_rst_n),
        .cmd_valid(gc_cmd_valid), .cmd_ready(gc_cmd_ready), .cmd_k(gc_cmd_k),
        .cmd_m_row(gc_cmd_m_row), .cmd_s_row(gc_cmd_s_row), .cmd_m_col(gc_cmd_m_col),
        .cmd_n_col(gc_cmd_n_col), .cmd_bias(gc_cmd_bias),
        .in_valid(gc_in_valid), .in_ready(gc_in_ready), .in_a(gc_in_a), .in_b(gc_in_b),
        .out_valid(gc_out_valid), .out_ready(gc_out_ready), .out_data(gc_out_data),
        .out_overflow(gc_out_ovf), .out_row(gc_out_row), .out_last(gc_out_last),
        .busy(gc_tile_busy)
    );

    out_packer #(.N(16), .FIFO_ROWS(16)) u_gc_packer (
        .clk(clk), .rst_n(gc_rst_n),
        .start(gc_start), .dim_mt(gc_dim_mt), .dim_nt(gc_dim_nt), .dim_batch(gc_dim_batch),
        .busy(gc_op_busy), .done(gc_op_done), .overflow(gc_overflow),
        .in_valid(gc_out_valid), .in_ready(gc_out_ready), .in_data(gc_out_data),
        .in_overflow(gc_out_ovf), .in_last(gc_out_last),
        .m_tdata(gc_m_tdata), .m_tvalid(gc_m_tvalid), .m_tready(gc_tready_out), .m_tlast(gc_m_tlast)
    );

    // ---------------- axil_regs ----------------
    localparam logic [31:0] AX_VERSION = 32'h5EED_0042;
    logic         ax_rst_n = 0, ax_awvalid = 0, ax_wvalid = 0, ax_bready = 0, ax_arvalid = 0;
    logic         ax_rready = 0, ax_busy = 0, ax_done = 0, ax_overflow = 0, ax_proto_err = 0;
    logic [5:0]   ax_awaddr = 0, ax_araddr = 0;
    logic [31:0]  ax_wdata = 0;
    logic [3:0]   ax_wstrb = 0;
    wire          ax_awready, ax_wready, ax_bvalid, ax_arready, ax_rvalid;
    wire  [1:0]   ax_bresp, ax_rresp;
    wire  [31:0]  ax_rdata;
    wire          ax_start, ax_soft_reset, ax_irq;
    wire  [10:0]  ax_dim_k;
    wire  [3:0]   ax_dim_mt, ax_dim_batch;
    wire  [6:0]   ax_dim_nt;
    wire  [2:0]   ax_op;
    wire  [10:0]  ax_op_len;
    wire  [15:0]  ax_op_rows;

    axil_regs #(.VERSION(AX_VERSION)) u_axil_regs (
        .clk(clk), .rst_n(ax_rst_n),
        .s_axil_awaddr(ax_awaddr), .s_axil_awvalid(ax_awvalid), .s_axil_awready(ax_awready),
        .s_axil_wdata(ax_wdata), .s_axil_wstrb(ax_wstrb), .s_axil_wvalid(ax_wvalid),
        .s_axil_wready(ax_wready), .s_axil_bresp(ax_bresp), .s_axil_bvalid(ax_bvalid),
        .s_axil_bready(ax_bready), .s_axil_araddr(ax_araddr), .s_axil_arvalid(ax_arvalid),
        .s_axil_arready(ax_arready), .s_axil_rdata(ax_rdata), .s_axil_rresp(ax_rresp),
        .s_axil_rvalid(ax_rvalid), .s_axil_rready(ax_rready),
        .start(ax_start), .soft_reset(ax_soft_reset), .dim_k(ax_dim_k), .dim_mt(ax_dim_mt),
        .dim_nt(ax_dim_nt), .dim_batch(ax_dim_batch),
        .op(ax_op), .op_len(ax_op_len), .op_rows(ax_op_rows),
        .busy(ax_busy), .done(ax_done),
        .overflow(ax_overflow), .proto_err(ax_proto_err), .irq(ax_irq)
    );

    // ---------------- op_engine ----------------
    logic          oe_rst_n = 0, oe_start = 0, oe_tvalid = 0, oe_tlast = 0, oe_m_tready = 0;
    logic [2:0]    oe_op = 0;
    logic [10:0]   oe_len = 1;
    logic [15:0]   oe_rows = 1;
    logic [127:0]  oe_tdata = 0;
    wire           oe_busy, oe_done, oe_overflow, oe_proto_err, oe_tready;
    wire           oe_m_tvalid, oe_m_tlast;
    wire  [127:0]  oe_m_tdata;

    op_engine u_op_engine (
        .clk(clk), .rst_n(oe_rst_n),
        .start(oe_start), .op(oe_op), .len(oe_len), .rows(oe_rows),
        .busy(oe_busy), .done(oe_done), .overflow(oe_overflow), .proto_err(oe_proto_err),
        .s_tdata(oe_tdata), .s_tvalid(oe_tvalid), .s_tready(oe_tready), .s_tlast(oe_tlast),
        .m_tdata(oe_m_tdata), .m_tvalid(oe_m_tvalid), .m_tready(oe_m_tready),
        .m_tlast(oe_m_tlast)
    );

    // ---------------- tpu_top ----------------
    // AXI4-Lite requests come from the ax_* signals above (ax_common.sv, ax_target = 1).
    localparam logic [31:0] TOP_VERSION = 32'h0001_0000;
    logic          top_rst_n = 0, top_tvalid = 0, top_tlast = 0, top_m_tready = 0;
    logic [127:0]  top_tdata = 0;
    wire           top_awready, top_wready, top_bvalid, top_arready, top_rvalid;
    wire  [1:0]    top_bresp, top_rresp;
    wire  [31:0]   top_rdata;
    wire           top_tready, top_m_tvalid, top_m_tlast, top_irq;
    wire  [127:0]  top_m_tdata;

    tpu_top #(.VERSION(TOP_VERSION)) u_tpu_top (
        .clk(clk), .rst_n(top_rst_n),
        .s_axil_awaddr(ax_awaddr), .s_axil_awvalid(ax_awvalid), .s_axil_awready(top_awready),
        .s_axil_wdata(ax_wdata), .s_axil_wstrb(ax_wstrb), .s_axil_wvalid(ax_wvalid),
        .s_axil_wready(top_wready), .s_axil_bresp(top_bresp), .s_axil_bvalid(top_bvalid),
        .s_axil_bready(ax_bready), .s_axil_araddr(ax_araddr), .s_axil_arvalid(ax_arvalid),
        .s_axil_arready(top_arready), .s_axil_rdata(top_rdata), .s_axil_rresp(top_rresp),
        .s_axil_rvalid(top_rvalid), .s_axil_rready(ax_rready),
        .s_axis_tdata(top_tdata), .s_axis_tvalid(top_tvalid), .s_axis_tready(top_tready),
        .s_axis_tlast(top_tlast),
        .m_axis_tdata(top_m_tdata), .m_axis_tvalid(top_m_tvalid), .m_axis_tready(top_m_tready),
        .m_axis_tlast(top_m_tlast), .irq(top_irq)
    );

    // ---------------- Pass/fail bookkeeping ----------------
    string test_name = "";
    int    errors = 0;
    int    max_errors = 10;

    // Single exit point: prints exactly one TEST PASSED / TEST FAILED line.
    task automatic tb_finish();
        if (errors == 0) $display("TEST PASSED: %s", test_name);
        else             $display("TEST FAILED: %s, %0d errors", test_name, errors);
        $finish;
    endtask

    task automatic tb_error(input string msg);
        errors++;
        $display("ERROR at %0t ns [%s]: %s", $time, test_name, msg);
        if (errors >= max_errors) begin
            $display("Stopping after %0d errors", errors);
            tb_finish();
        end
    endtask

    // Integer plusarg +<name>=<n>, or default_value when absent.
    function automatic int tb_plusarg_int(input string name, input int default_value);
        int value;
        if ($value$plusargs({name, "=%d"}, value)) return value;
        return default_value;
    endfunction

    // ---------------- Tests ----------------
    `include "test_factory.sv"

    initial begin
        longint timeout_ns;
        timeout_ns = 1_000_000_000;
        void'($value$plusargs("TIMEOUT_NS=%d", timeout_ns));
        #(timeout_ns);
        tb_error($sformatf("timeout after %0d ns", timeout_ns));
        tb_finish();
    end

    initial begin
        max_errors = tb_plusarg_int("MAX_ERRORS", 10);
        if (!$value$plusargs("TESTNAME=%s", test_name)) begin
            test_name = "<none>";
            tb_error("no +TESTNAME given");
            tb_list_tests();
            tb_finish();
        end
        $display("Running %s (FIFO %0dx%0d, array %0dx%0d, skew %0dx%0d, drain %0dx%0d)",
                 test_name, FIFO_DATA_WIDTH, FIFO_DEPTH, SA_ROWS, SA_COLS,
                 SKEW_LANES, SKEW_WIDTH, DR_ROWS, DR_COLS);
        tb_run_test(test_name);
        tb_finish();
    end
endmodule
