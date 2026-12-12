`timescale 1ns/1ps

// Result rows -> AXI4-Stream master (spec, Stream Format, Output).
//
// A result row of the GEMM Tile is 16 Q.16 values (512 bits). The packer writes every
// row into the Output FIFO as one word (in_ready = not full), so the GEMM Tile can drain
// a whole tile (16 rows) in 16 cycles. On the read side a beat counter cuts the oldest
// row into 4 beats of 128 bits (beat b = values 4b .. 4b+3, value 4b in bits 31:0); the
// row is removed from the FIFO with its fourth beat. With m_tready = 1 the stream runs
// at one beat per cycle.
//
// tlast: the job has BATCH * NT * MT tiles (taken at start); a row with in_last = 1 ends
// a tile. The last row of the last tile is stored with a tlast flag, and its fourth
// beat carries m_tlast. done pulses when that beat is taken.
//
// overflow pulses for one cycle when a row with any in_overflow bit is taken.
//
// Spec: docs/hw/out_packer.md (OP1-OP7).
module out_packer #(
    parameter int N          = 16,           // values per row
    parameter int FIFO_ROWS  = 16,           // Output FIFO depth in rows (= one tile)
    localparam int BEATS     = N / 4,
    localparam int BEAT_W    = (BEATS > 1) ? $clog2(BEATS) : 1
) (
    input  logic               clk,
    input  logic               rst_n,

    // job
    input  logic               start,         // one cycle, with the dimensions below
    input  logic [3:0]         dim_mt,
    input  logic [6:0]         dim_nt,
    input  logic [3:0]         dim_batch,
    output logic               busy,          // the job's last beat has not been sent yet
    output logic               done,          // one cycle: the last beat was taken
    output logic               overflow,      // one cycle: a row with an overflow was taken

    // result rows (GEMM Tile out_*)
    input  logic               in_valid,
    output logic               in_ready,
    input  wire  signed [31:0] in_data [N],
    input  logic [N-1:0]       in_overflow,
    input  logic               in_last,       // last row of a tile

    // AXI4-Stream master
    output logic [127:0]       m_tdata,
    output logic               m_tvalid,
    input  logic               m_tready,
    output logic               m_tlast
);
    // ---------------- job ----------------
    logic [14:0] tiles_q, tile_cnt;           // up to 12 * 96 * 8 = 9216 tiles
    logic        last_tile, row_take;
    assign last_tile = (tile_cnt == tiles_q - 1'b1);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            busy     <= 1'b0;
            tiles_q  <= '0;
            tile_cnt <= '0;
            overflow <= 1'b0;
        end
        else begin
            overflow <= row_take && (|in_overflow);
            if (start && !busy) begin
                tiles_q  <= 15'(dim_batch * dim_nt * dim_mt);
                tile_cnt <= '0;
                busy     <= 1'b1;
            end
            if (row_take && busy && in_last) begin
                tile_cnt <= tile_cnt + 1'b1;
            end
            if (done) begin
                busy <= 1'b0;
            end
        end
    end

    // ---------------- Output FIFO: one row and its tlast flag per word ----------------
    logic              fifo_full, fifo_empty, beat_take;
    logic [32*N:0]     wr_word, rd_word;
    logic [BEAT_W-1:0] beat;

    assign in_ready  = !fifo_full;
    assign row_take  = in_valid && in_ready;
    always_comb begin
        wr_word[32*N] = busy && in_last && last_tile;
        for (int j = 0; j < N; j++) begin
            wr_word[32*j +: 32] = in_data[j];
        end
    end

    sync_fifo #(.DATA_WIDTH(32 * N + 1), .DEPTH(FIFO_ROWS)) u_fifo (
        .clk(clk), .rst_n(rst_n),
        .wr_en(row_take), .wr_data(wr_word),
        .rd_en(beat_take && beat == BEAT_W'(BEATS - 1)), .rd_data(rd_word),
        .full(fifo_full), .empty(fifo_empty), .level()
    );

    // ---------------- beat select ----------------
    assign m_tvalid  = !fifo_empty;
    assign beat_take = m_tvalid && m_tready;
    assign m_tdata   = rd_word[128*beat +: 128];
    assign m_tlast   = m_tvalid && rd_word[32*N] && beat == BEAT_W'(BEATS - 1);
    assign done      = beat_take && m_tlast;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            beat <= '0;
        end else if (beat_take) begin
            beat <= (beat == BEAT_W'(BEATS - 1)) ? '0 : beat + 1'b1;
        end
    end

    // synthesis translate_off
    initial begin
        if (N % 4 != 0) begin
            $fatal(1, "out_packer: N must be a multiple of 4");
        end
    end
    // synthesis translate_on
endmodule
