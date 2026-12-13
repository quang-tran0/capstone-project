`timescale 1ns/1ps

// Top level of the GEMM engine in the KV260 block design (spec, chapter Interface).
//
//   s_axil  : job registers (axil_regs)
//   s_axis  : input stream of a job: ROW and COL packets (gemm_loader) for a GEMM job,
//             rows (op_engine) for an operator job
//   m_axis  : results: 4 beats per row of 16 Q.16 values (out_packer), or operator rows
//             (op_engine)
//   irq     : job done (STATUS.DONE and CTRL.IRQ_EN)
//
// Datapath: gemm_loader -> a_buffer / b_tile_buffer -> gemm_tile -> out_packer, run by
// gemm_ctrl. OP selects the job: 0 runs a GEMM job, 1..4 an operator job in op_engine
// (quantize, LayerNorm, softmax, GELU); 5..7 are reserved and START is ignored. Both
// streams are switched by OP, which cannot change while a job runs. The A Buffer and the B Tile Buffer are read together by the controller,
// so their beats reach the GEMM Tile in the same cycle.
//
// Reset: rst_n resets everything. CTRL.SOFT_RESET resets the datapath only (loader,
// buffers' read pipelines and bank state, controller, tile, packer); the registers keep
// their values. The datapath reset is registered once, so it reaches the datapath one
// cycle after rst_n or the soft reset pulse.
//
// Spec: docs/hw/01 - Interface.md and docs/hw/02 - Architecture.md.
module tpu_top #(
    parameter logic [31:0] VERSION = 32'h0002_0000,
    localparam int K_MAX  = 1536,
    localparam int MT_MAX = 8
) (
    input  logic         clk,
    input  logic         rst_n,

    // AXI4-Lite slave
    input  logic [5:0]   s_axil_awaddr,
    input  logic         s_axil_awvalid,
    output logic         s_axil_awready,
    input  logic [31:0]  s_axil_wdata,
    input  logic [3:0]   s_axil_wstrb,
    input  logic         s_axil_wvalid,
    output logic         s_axil_wready,
    output logic [1:0]   s_axil_bresp,
    output logic         s_axil_bvalid,
    input  logic         s_axil_bready,
    input  logic [5:0]   s_axil_araddr,
    input  logic         s_axil_arvalid,
    output logic         s_axil_arready,
    output logic [31:0]  s_axil_rdata,
    output logic [1:0]   s_axil_rresp,
    output logic         s_axil_rvalid,
    input  logic         s_axil_rready,

    // AXI4-Stream slave, operands
    input  logic [127:0] s_axis_tdata,
    input  logic         s_axis_tvalid,
    output logic         s_axis_tready,
    input  logic         s_axis_tlast,

    // AXI4-Stream master, results
    output logic [127:0] m_axis_tdata,
    output logic         m_axis_tvalid,
    input  logic         m_axis_tready,
    output logic         m_axis_tlast,

    output logic         irq
);
    // ---------------- registers ----------------
    logic        start, soft_reset, busy, done, overflow, proto_err;
    logic [10:0] dim_k;
    logic [3:0]  dim_mt, dim_batch;
    logic [6:0]  dim_nt;
    logic [2:0]  op;
    logic [10:0] op_len;
    logic [15:0] op_rows;
    logic        gemm_start, gemm_busy, gemm_done, gemm_ovf, gemm_perr;
    logic        ops_start, ops_busy, ops_done, ops_ovf, ops_perr;
    logic        is_gemm;

    axil_regs #(.VERSION(VERSION)) u_regs (
        .clk, .rst_n,
        .s_axil_awaddr, .s_axil_awvalid, .s_axil_awready, .s_axil_wdata, .s_axil_wstrb,
        .s_axil_wvalid, .s_axil_wready, .s_axil_bresp, .s_axil_bvalid, .s_axil_bready,
        .s_axil_araddr, .s_axil_arvalid, .s_axil_arready, .s_axil_rdata, .s_axil_rresp,
        .s_axil_rvalid, .s_axil_rready,
        .start, .soft_reset, .dim_k, .dim_mt, .dim_nt, .dim_batch,
        .op, .op_len, .op_rows,
        .busy, .done, .overflow, .proto_err, .irq
    );

    assign is_gemm    = (op == 3'd0);
    assign gemm_start = start && is_gemm;
    assign ops_start  = start && (op >= 3'd1) && (op <= 3'd4);
    assign busy       = gemm_busy || ops_busy;
    assign done       = gemm_done || ops_done;
    assign overflow   = gemm_ovf || ops_ovf;
    assign proto_err  = gemm_perr || ops_perr;

    // ---------------- datapath reset ----------------
    logic dp_rst_n;
    always_ff @(posedge clk) dp_rst_n <= rst_n && !soft_reset;

    // ---------------- GEMM Loader ----------------
    logic          a_wr_en, b_wr_en, b_commit, bank_ready, a_ready, a_release, ld_busy;
    logic          ld_tready;
    logic [13:0]   a_wr_addr, a_rd_addr;
    logic [10:0]   b_wr_addr, b_rd_addr;
    logic [127:0]  a_wr_data, b_wr_data, a_rd_data, b_rd_data;
    logic [2:0]    row_sel;
    logic [19:0]   row_m_row [16];
    logic signed [6:0] row_s_row [16];

    gemm_loader #(.K_MAX(K_MAX), .MT_MAX(MT_MAX)) u_loader (
        .clk, .rst_n(dp_rst_n),
        .start(gemm_start), .dim_k, .dim_mt, .dim_nt, .dim_batch, .busy(ld_busy),
        .proto_err(gemm_perr),
        .s_tdata(s_axis_tdata), .s_tvalid(s_axis_tvalid && is_gemm), .s_tready(ld_tready),
        .s_tlast(s_axis_tlast),
        .a_wr_en, .a_wr_addr, .a_wr_data,
        .b_bank_ready(bank_ready), .b_wr_en, .b_wr_addr, .b_wr_data, .b_commit,
        .a_ready, .a_release, .row_sel, .row_m_row, .row_s_row
    );

    // ---------------- buffers ----------------
    logic req_valid, a_req_ready, b_req_ready, tag_hdr, rd_ready;
    logic a_rd_valid, b_rd_valid, a_rd_tag, b_rd_tag, tile_valid, b_release;

    a_buffer #(.WIDTH(128), .DEPTH(MT_MAX * K_MAX), .TAG_WIDTH(1)) u_abuf (
        .clk, .rst_n(dp_rst_n),
        .wr_en(a_wr_en), .wr_addr(a_wr_addr), .wr_data(a_wr_data),
        .rd_req_valid(req_valid), .rd_req_ready(a_req_ready), .rd_addr(a_rd_addr),
        .rd_tag_in(tag_hdr), .rd_valid(a_rd_valid), .rd_ready(rd_ready),
        .rd_data(a_rd_data), .rd_tag(a_rd_tag)
    );

    b_tile_buffer #(.WIDTH(128), .BANK_DEPTH(2048), .TAG_WIDTH(1)) u_bbuf (
        .clk, .rst_n(dp_rst_n),
        .wr_bank_ready(bank_ready), .wr_en(b_wr_en), .wr_addr(b_wr_addr),
        .wr_data(b_wr_data), .wr_commit(b_commit),
        .rd_tile_valid(tile_valid), .rd_release(b_release),
        .rd_req_valid(req_valid), .rd_req_ready(b_req_ready), .rd_addr(b_rd_addr),
        .rd_tag_in(tag_hdr), .rd_valid(b_rd_valid), .rd_ready(rd_ready),
        .rd_data(b_rd_data), .rd_tag(b_rd_tag)
    );

    // ---------------- GEMM Controller ----------------
    logic          cmd_valid, cmd_ready, in_valid, in_ready, out_done;
    logic [10:0]   cmd_k;
    logic [19:0]   cmd_m_row [16];
    logic signed [6:0]  cmd_s_row [16];
    logic [6:0]    cmd_m_col [16];
    logic [4:0]    cmd_n_col [16];
    logic signed [31:0] cmd_bias [16];

    gemm_ctrl #(.K_MAX(K_MAX), .MT_MAX(MT_MAX)) u_ctrl (
        .clk, .rst_n(dp_rst_n),
        .start(gemm_start), .dim_k, .dim_mt, .dim_nt, .dim_batch, .busy(gemm_busy),
        .done(gemm_done), .out_done,
        .a_ready, .a_release, .row_sel, .row_m_row, .row_s_row,
        .rd_req_valid(req_valid), .a_rd_req_ready(a_req_ready), .b_rd_req_ready(b_req_ready),
        .a_rd_addr, .b_rd_addr, .rd_tag_hdr(tag_hdr),
        .b_rd_valid, .b_rd_data, .b_rd_tag_hdr(b_rd_tag), .rd_ready,
        .b_tile_valid(tile_valid), .b_release,
        .cmd_valid, .cmd_ready, .cmd_k, .cmd_m_row, .cmd_s_row, .cmd_m_col, .cmd_n_col,
        .cmd_bias, .in_valid, .in_ready
    );

    // ---------------- GEMM Tile ----------------
    logic signed [7:0]  in_a [16], in_b [16];
    logic               out_valid, out_ready, out_last, tile_busy;
    logic signed [31:0] out_data [16];
    logic [15:0]        out_ovf;
    logic [3:0]         out_row;

    for (genvar i = 0; i < 16; i++) begin : lanes
        assign in_a[i] = a_rd_data[8*i +: 8];
        assign in_b[i] = b_rd_data[8*i +: 8];
    end

    gemm_tile #(.N(16), .K_MAX(K_MAX)) u_tile (
        .clk, .rst_n(dp_rst_n),
        .cmd_valid, .cmd_ready, .cmd_k, .cmd_m_row, .cmd_s_row, .cmd_m_col, .cmd_n_col,
        .cmd_bias, .in_valid, .in_ready, .in_a, .in_b,
        .out_valid, .out_ready, .out_data, .out_overflow(out_ovf), .out_row, .out_last,
        .busy(tile_busy)
    );

    // ---------------- Output Packer ----------------
    logic         op_busy, pk_tvalid, pk_tlast;
    logic [127:0] pk_tdata;

    out_packer #(.N(16), .FIFO_ROWS(16)) u_packer (
        .clk, .rst_n(dp_rst_n),
        .start(gemm_start), .dim_mt, .dim_nt, .dim_batch, .busy(op_busy), .done(out_done),
        .overflow(gemm_ovf),
        .in_valid(out_valid), .in_ready(out_ready), .in_data(out_data),
        .in_overflow(out_ovf), .in_last(out_last),
        .m_tdata(pk_tdata), .m_tvalid(pk_tvalid), .m_tready(m_axis_tready && is_gemm),
        .m_tlast(pk_tlast)
    );

    // ---------------- Operator Engine ----------------
    logic         ops_tready, ops_tvalid, ops_tlast;
    logic [127:0] ops_tdata;

    op_engine u_ops (
        .clk, .rst_n(dp_rst_n),
        .start(ops_start), .op, .len(op_len), .rows(op_rows),
        .busy(ops_busy), .done(ops_done), .overflow(ops_ovf), .proto_err(ops_perr),
        .s_tdata(s_axis_tdata), .s_tvalid(s_axis_tvalid && !is_gemm), .s_tready(ops_tready),
        .s_tlast(s_axis_tlast),
        .m_tdata(ops_tdata), .m_tvalid(ops_tvalid), .m_tready(m_axis_tready && !is_gemm),
        .m_tlast(ops_tlast)
    );

    // ---------------- stream switch ----------------
    assign s_axis_tready = is_gemm ? ld_tready : ops_tready;
    assign m_axis_tdata  = is_gemm ? pk_tdata  : ops_tdata;
    assign m_axis_tvalid = is_gemm ? pk_tvalid : ops_tvalid;
    assign m_axis_tlast  = is_gemm ? pk_tlast  : ops_tlast;
endmodule
