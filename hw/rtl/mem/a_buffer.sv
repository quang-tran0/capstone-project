`timescale 1ns/1ps

// Whole A matrix of a job in URAM: DEPTH beats of WIDTH bits (default 8 row tiles x
// 1536 beats x 128 bits = 6 URAM288: 2 wide x 3 deep). Beat k of row tile rt is at
// address rt * 1536 + k.
//
//   write port: one beat per cycle, always taken (gemm_loader)
//   read port : request (rd_req_valid / rd_req_ready, rd_addr) and data
//               (rd_valid / rd_ready, rd_data), LATENCY = 3 cycles: URAM read,
//               URAM output register, cascade register. The whole read pipeline
//               holds while rd_valid = 1 and rd_ready = 0; rd_req_ready is 1 when
//               the pipeline moves.
//   rd_tag    : side information returned with the data (e.g. the last-beat flag).
//
// A read of an address written in the same cycle returns the old or the new word
// (not specified); the loader writes the whole A before the controller reads it.
//
// Spec: docs/hw/buffers.md (BF1-BF6).
module a_buffer #(
    parameter int WIDTH     = 128,
    parameter int DEPTH     = 12288,
    parameter int TAG_WIDTH = 1,
    localparam int AW       = $clog2(DEPTH)
) (
    input  logic                 clk,
    input  logic                 rst_n,

    input  logic                 wr_en,
    input  logic [AW-1:0]        wr_addr,
    input  logic [WIDTH-1:0]     wr_data,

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

    (* ram_style = "ultra" *) logic [WIDTH-1:0] mem [DEPTH];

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

    // write port
    always_ff @(posedge clk) begin
        if (wr_en) begin
            mem[wr_addr] <= wr_data;
        end
    end

    // read pipeline: memory read, output register, cascade register
    logic [WIDTH-1:0]     d1, d2;
    logic [TAG_WIDTH-1:0] t1, t2;
    always_ff @(posedge clk) begin
        if (adv) begin
            if (rd_req_valid) begin
                d1 <= mem[rd_addr];
            end
            d2      <= d1;
            rd_data <= d2;
            t1      <= rd_tag_in;
            t2      <= t1;
            rd_tag  <= t2;
        end
    end
endmodule
