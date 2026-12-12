`timescale 1ns/1ps

// Two B tiles in URAM, ping-pong: the controller reads one tile while the loader
// writes the next. Two banks of BANK_DEPTH beats of WIDTH bits (default 2 x 2048 x
// 128 bits = 2 URAM288, 2 wide). Beat k of a tile is at bank address k (k < 1536);
// the rest of a bank is free for the loader.
//
//   write side: wr_bank_ready = a free bank exists. Beats go to the write bank
//               (wr_en, wr_addr within the bank); wr_commit marks the tile complete,
//               the bank becomes full and the write side moves to the other bank.
//               wr_en and wr_commit are ignored while wr_bank_ready = 0.
//   read side : rd_tile_valid = a full bank exists. Reads (same request / data
//               pipeline as a_buffer, LATENCY = 3) address the read bank;
//               rd_release frees it and the read side moves to the other bank.
//               rd_release is ignored while rd_tile_valid = 0. Reads already issued
//               keep the bank they were issued to.
//
// Spec: docs/hw/buffers.md (BF1-BF9).
module b_tile_buffer #(
    parameter int WIDTH      = 128,
    parameter int BANK_DEPTH = 2048,
    parameter int TAG_WIDTH  = 1,
    localparam int AW        = $clog2(BANK_DEPTH)
) (
    input  logic                 clk,
    input  logic                 rst_n,

    output logic                 wr_bank_ready,
    input  logic                 wr_en,
    input  logic [AW-1:0]        wr_addr,
    input  logic [WIDTH-1:0]     wr_data,
    input  logic                 wr_commit,

    output logic                 rd_tile_valid,
    input  logic                 rd_release,
    input  logic                 rd_req_valid,
    output logic                 rd_req_ready,
    input  logic [AW-1:0]        rd_addr,
    input  logic [TAG_WIDTH-1:0] rd_tag_in,

    output logic                 rd_valid,
    input  logic                 rd_ready,
    output logic [WIDTH-1:0]     rd_data,
    output logic [TAG_WIDTH-1:0] rd_tag
);
    localparam int LATENCY = 3;

    (* ram_style = "ultra" *) logic [WIDTH-1:0] mem [2 * BANK_DEPTH];

    // ---------------- bank control ----------------
    logic       wptr, rptr;           // bank written / read
    logic [1:0] full;                 // number of full banks, 0..2
    logic       commit, release_;
    assign wr_bank_ready = (full != 2);
    assign rd_tile_valid = (full != 0);
    assign commit   = wr_commit  && wr_bank_ready;
    assign release_ = rd_release && rd_tile_valid;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            wptr <= 1'b0;
            rptr <= 1'b0;
            full <= '0;
        end
        else begin
            if (commit) begin
                wptr <= !wptr;
            end
            if (release_) begin
                rptr <= !rptr;
            end
            if (commit && !release_) begin
                full <= full + 1'b1;
            end else if (release_ && !commit) begin
                full <= full - 1'b1;
            end
        end
    end

    // ---------------- write port ----------------
    always_ff @(posedge clk) begin
        if (wr_en && wr_bank_ready) begin
            mem[{wptr, wr_addr}] <= wr_data;
        end
    end

    // ---------------- read pipeline (as a_buffer) ----------------
    logic adv;
    logic [LATENCY:1] v;
    assign adv          = !v[LATENCY] || rd_ready;
    assign rd_req_ready = adv;
    assign rd_valid     = v[LATENCY];

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            v <= '0;
        end else if (adv) begin
            v <= {v[LATENCY-1:1], rd_req_valid};
        end
    end

    logic [WIDTH-1:0]     d1, d2;
    logic [TAG_WIDTH-1:0] t1, t2;
    always_ff @(posedge clk) begin
        if (adv) begin
            if (rd_req_valid) begin
                d1 <= mem[{rptr, rd_addr}];
            end
            d2      <= d1;
            rd_data <= d2;
            t1      <= rd_tag_in;
            t2      <= t1;
            rd_tag  <= t2;
        end
    end
endmodule
