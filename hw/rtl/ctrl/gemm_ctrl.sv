`timescale 1ns/1ps

// GEMM Controller: runs the loops of a job (spec, Tiling and On-chip Buffers)
//
//   repeat BATCH times:                      # sub-job: A and Row Table from the loader
//     for ct in 0 .. NT-1:                   # B tile ct in the read bank of the B buffer
//       for rt in 0 .. MT-1:  one tile command, K beats of A and B
//
// Two independent parts:
//
//   read side   : issues the buffer reads. Per column tile it first reads the 6 header
//                 beats of the COL packet (bank words K_MAX .. K_MAX+5), then the K beats
//                 of every row tile (A address rt * K_MAX + k, B address k). The A Buffer
//                 and the B Tile Buffer are always read together (A reads address 0 for a
//                 header beat), so their pipelines move in lockstep and their beats reach
//                 the GEMM Tile together. The read tag marks header beats: they go to the
//                 column field register, the others to the GEMM Tile.
//                 After the last read of a column tile the B bank is released.
//   command side: issues one tile command per (ct, rt): K, the row fields of row tile rt
//                 (Row Table of the loader, row_sel = rt) and the column fields of ct (from
//                 the header beats). The command of the last row tile of ct is always taken
//                 before the header of ct+1 can come out of the read pipeline (the beats of
//                 that tile come first and the tile takes them only after its command), so
//                 one column field register is enough.
//
// a_release is given when the last read and the last command of a sub-job are done; the
// loader may then overwrite A and the Row Table. The job ends (done) when the Output
// Packer has sent the last beat (out_done).
//
// Spec: docs/hw/gemm_ctrl.md (GC1-GC8).
module gemm_ctrl #(
    parameter int K_MAX  = 1536,
    parameter int MT_MAX = 8,
    localparam int K_W   = $clog2(K_MAX + 1),
    localparam int AA_W  = $clog2(MT_MAX * K_MAX),
    localparam int BA_W  = $clog2(K_MAX + 6),
    localparam int RT_W  = $clog2(MT_MAX)
) (
    input  logic               clk,
    input  logic               rst_n,

    // job
    input  logic               start,
    input  logic [K_W-1:0]     dim_k,
    input  logic [3:0]         dim_mt,
    input  logic [6:0]         dim_nt,
    input  logic [3:0]         dim_batch,
    output logic               busy,          // from start until the last result beat
    output logic               done,          // one cycle, with the last result beat
    input  logic               out_done,      // Output Packer: last beat taken

    // GEMM Loader: A of a sub-job and Row Table
    input  logic               a_ready,
    output logic               a_release,
    output logic [RT_W-1:0]    row_sel,
    input  wire         [19:0] row_m_row [16],
    input  wire  signed [6:0]  row_s_row [16],

    // buffer read requests (A Buffer and B Tile Buffer together)
    output logic               rd_req_valid,
    input  logic               a_rd_req_ready,
    input  logic               b_rd_req_ready,
    output logic [AA_W-1:0]    a_rd_addr,
    output logic [BA_W-1:0]    b_rd_addr,
    output logic               rd_tag_hdr,    // tag of the request: header beat

    // buffer read data (B side; the A side is in lockstep)
    input  logic               b_rd_valid,
    input  logic [127:0]       b_rd_data,
    input  logic               b_rd_tag_hdr,
    output logic               rd_ready,      // to both buffers

    // B Tile Buffer banks
    input  logic               b_tile_valid,
    output logic               b_release,

    // GEMM Tile
    output logic               cmd_valid,
    input  logic               cmd_ready,
    output logic [K_W-1:0]     cmd_k,
    output logic        [19:0] cmd_m_row [16],
    output logic signed [6:0]  cmd_s_row [16],
    output logic        [6:0]  cmd_m_col [16],
    output logic        [4:0]  cmd_n_col [16],
    output logic signed [31:0] cmd_bias  [16],
    output logic               in_valid,
    input  logic               in_ready
);
    // ---------------- job ----------------
    logic [K_W-1:0] k_q;
    logic [3:0]     mt_q, batch_q;
    logic [6:0]     nt_q;
    logic           job_start;
    assign job_start = start && !busy;
    assign done      = busy && out_done;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            busy <= 1'b0;
            {k_q, mt_q, nt_q, batch_q} <= '0;
        end
        else begin
            if (job_start) begin
                busy <= 1'b1;
                k_q <= dim_k; mt_q <= dim_mt; nt_q <= dim_nt; batch_q <= dim_batch;
            end
            else if (done) begin
                busy <= 1'b0;
            end
        end
    end

    // ---------------- read side ----------------
    typedef enum logic [2:0] {R_IDLE, R_WAIT_A, R_WAIT_B, R_HDR, R_STREAM, R_WAIT_REL} rstate_t;
    rstate_t        rs;
    logic [3:0]     r_bt;
    logic [6:0]     r_ct;
    logic [RT_W:0]  r_rt;
    logic [K_W-1:0] r_k;
    logic [2:0]     r_h;
    logic [AA_W-1:0] r_base;                 // rt * K_MAX
    logic           rel_pending;             // last read of the sub-job issued, A not released
    logic           issue, last_k, last_rt, last_ct;

    assign rd_req_valid = (rs == R_HDR) || (rs == R_STREAM);
    assign issue        = rd_req_valid && a_rd_req_ready && b_rd_req_ready;
    assign rd_tag_hdr   = (rs == R_HDR);
    assign last_k       = (r_k == k_q - 1'b1);
    assign last_rt      = (r_rt == mt_q - 1'b1);
    assign last_ct      = (r_ct == nt_q - 1'b1);
    assign b_release    = issue && (rs == R_STREAM) && last_k && last_rt;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            rs          <= R_IDLE;
            rel_pending <= 1'b0;
            {r_bt, r_ct, r_rt, r_k, r_h, r_base, a_rd_addr, b_rd_addr} <= '0;
        end
        else begin
            if (a_release) begin
                rel_pending <= 1'b0;
            end
            case (rs)
                R_IDLE: if (job_start) begin
                    r_bt <= '0;
                    rs   <= R_WAIT_A;
                end
                R_WAIT_A: if (a_ready && !rel_pending) begin
                    r_ct <= '0;
                    rs   <= R_WAIT_B;
                end
                R_WAIT_B: if (b_tile_valid) begin
                    r_h       <= '0;
                    a_rd_addr <= '0;
                    b_rd_addr <= BA_W'(K_MAX);
                    rs        <= R_HDR;
                end
                R_HDR: if (issue) begin
                    r_h       <= r_h + 1'b1;
                    b_rd_addr <= b_rd_addr + 1'b1;
                    if (r_h == 3'd5) begin
                        r_rt      <= '0;
                        r_k       <= '0;
                        r_base    <= '0;
                        a_rd_addr <= '0;
                        b_rd_addr <= '0;
                        rs        <= R_STREAM;
                    end
                end
                R_STREAM: if (issue) begin
                    r_k       <= r_k + 1'b1;
                    a_rd_addr <= a_rd_addr + 1'b1;
                    b_rd_addr <= b_rd_addr + 1'b1;
                    if (last_k) begin
                        r_k       <= '0;
                        b_rd_addr <= '0;
                        if (last_rt) begin
                            if (last_ct) begin
                                rel_pending <= 1'b1;
                                rs          <= R_WAIT_REL;
                            end
                            else begin
                                r_ct <= r_ct + 1'b1;
                                rs   <= R_WAIT_B;
                            end
                        end
                        else begin
                            r_rt      <= r_rt + 1'b1;
                            r_base    <= r_base + AA_W'(K_MAX);
                            a_rd_addr <= r_base + AA_W'(K_MAX);
                        end
                    end
                end
                R_WAIT_REL: if (!rel_pending) begin
                    if (r_bt == batch_q - 1'b1) begin
                        rs <= R_IDLE;
                    end else begin
                        r_bt <= r_bt + 1'b1;
                        rs   <= R_WAIT_A;
                    end
                end
                default: rs <= R_IDLE;
            endcase
        end
    end

    // ---------------- read data ----------------
    // Header beats are always taken; operand beats go to the GEMM Tile.
    assign rd_ready = b_rd_tag_hdr || in_ready;
    assign in_valid = b_rd_valid && !b_rd_tag_hdr;

    logic [2:0] h_rx;
    logic       hdr_take, col_valid;
    assign hdr_take = b_rd_valid && b_rd_tag_hdr;

    // header beats 0, 1: 8 words of 16 bits {4'b0, n_col, m_col} each (columns 8h .. 8h+7);
    // beats 2 .. 5: 4 bias words of 32 bits each (columns 4(h-2) .. 4(h-2)+3)
    always_ff @(posedge clk) begin
        if (hdr_take) begin
            for (int c = 0; c < 8; c++) begin
                if (h_rx < 3'd2) begin
                    cmd_m_col[8*h_rx[0] + c] <= b_rd_data[16*c +: 7];
                    cmd_n_col[8*h_rx[0] + c] <= b_rd_data[16*c + 7 +: 5];
                end
            end
            for (int c = 0; c < 4; c++) begin
                if (h_rx >= 3'd2) begin
                    cmd_bias[4*(h_rx - 3'd2) + c] <= b_rd_data[32*c +: 32];
                end
            end
        end
    end

    // ---------------- command side ----------------
    typedef enum logic [1:0] {C_IDLE, C_RUN, C_WAIT_REL} cstate_t;
    cstate_t       cs;
    logic [3:0]    c_bt;
    logic [6:0]    c_ct;
    logic [RT_W:0] c_rt;
    logic          cmd_take;

    assign cmd_valid = (cs == C_RUN) && col_valid && a_ready;
    assign cmd_take  = cmd_valid && cmd_ready;
    assign cmd_k     = k_q;
    assign row_sel   = c_rt[RT_W-1:0];
    assign a_release = (cs == C_WAIT_REL) && rel_pending;
    for (genvar i = 0; i < 16; i++) begin : row_fields
        assign cmd_m_row[i] = row_m_row[i];
        assign cmd_s_row[i] = row_s_row[i];
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            cs        <= C_IDLE;
            col_valid <= 1'b0;
            h_rx      <= '0;
            {c_bt, c_ct, c_rt} <= '0;
        end
        else begin
            if (hdr_take) begin
                h_rx <= (h_rx == 3'd5) ? '0 : h_rx + 1'b1;
                if (h_rx == 3'd5) begin
                    col_valid <= 1'b1;
                end
            end
            case (cs)
                C_IDLE: if (job_start) begin
                    c_bt <= '0; c_ct <= '0; c_rt <= '0;
                    cs   <= C_RUN;
                end
                C_RUN: if (cmd_take) begin
                    c_rt <= c_rt + 1'b1;
                    if (c_rt == mt_q - 1'b1) begin
                        c_rt      <= '0;
                        col_valid <= 1'b0;
                        if (c_ct == nt_q - 1'b1) begin
                            c_ct <= '0;
                            cs   <= C_WAIT_REL;
                        end
                        else begin
                            c_ct <= c_ct + 1'b1;
                        end
                    end
                end
                C_WAIT_REL: if (rel_pending) begin            // a_release this cycle
                    if (c_bt == batch_q - 1'b1) begin
                        cs <= C_IDLE;
                    end else begin
                        c_bt <= c_bt + 1'b1;
                        cs   <= C_RUN;
                    end
                end
                default: cs <= C_IDLE;
            endcase
        end
    end
endmodule
