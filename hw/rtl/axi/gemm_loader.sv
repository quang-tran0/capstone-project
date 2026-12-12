`timescale 1ns/1ps

// AXI4-Stream slave that parses the input stream of a job (spec, Stream Format):
//
//   repeat BATCH times:
//     MT ROW packets: 4 header beats (16 words of 32 bits {5'b0, s_row[6:0], m_row[19:0]})
//                     + K beats of A                       -> row scale table, a_buffer
//     NT COL packets: 2 header beats (16 x {4'b0, n_col[4:0], m_col[6:0]})
//                     + 4 header beats (16 x bias, 32 bits)
//                     + K beats of B                       -> b_tile_buffer bank
//
// Beat k of row tile rt goes to a_buffer address rt * K_MAX + k. A COL packet goes into
// the write bank of the b_tile_buffer: its 6 header beats at addresses K_MAX .. K_MAX+5,
// its K beats at 0 .. K-1, then the bank is committed. s_tready is 0 while no bank is
// free, and, from the second sub-job on, until the controller has released the A of
// the previous sub-job (a_release), since the A Buffer and the row table are reused.
//
// tlast: required on the last beat of the job, allowed on the last beat of a ROW section
// (end of the PS "in" transfer of a weight job), anywhere else a protocol error
// (proto_err, sticky until the next start). A missing final tlast is also an error. The
// loader always consumes exactly the beats the dimensions give.
//
// Spec: docs/hw/gemm_loader.md (LD1-LD8).
module gemm_loader #(
    parameter int K_MAX  = 1536,
    parameter int MT_MAX = 8,
    localparam int K_W   = $clog2(K_MAX + 1),
    localparam int AA_W  = $clog2(MT_MAX * K_MAX),
    localparam int BA_W  = $clog2(K_MAX + 6),           // bank address: K_MAX + 6 words
    localparam int RT_W  = $clog2(MT_MAX)
) (
    input  logic               clk,
    input  logic               rst_n,

    // job
    input  logic               start,          // one cycle, with the dimensions below
    input  logic [K_W-1:0]     dim_k,          // 1 .. K_MAX
    input  logic [3:0]         dim_mt,         // 1 .. MT_MAX
    input  logic [6:0]         dim_nt,         // 1 .. 96
    input  logic [3:0]         dim_batch,      // 1 .. 12
    output logic               busy,
    output logic               proto_err,

    // AXI4-Stream slave
    input  logic [127:0]       s_tdata,
    input  logic               s_tvalid,
    output logic               s_tready,
    input  logic               s_tlast,

    // a_buffer write port
    output logic               a_wr_en,
    output logic [AA_W-1:0]    a_wr_addr,
    output logic [127:0]       a_wr_data,

    // b_tile_buffer write side
    input  logic               b_bank_ready,
    output logic               b_wr_en,
    output logic [BA_W-1:0]    b_wr_addr,
    output logic [127:0]       b_wr_data,
    output logic               b_commit,

    // A of a sub-job: loaded / released by the controller
    output logic               a_ready,
    input  logic               a_release,

    // row scale table, read by the controller
    input  logic [RT_W-1:0]    row_sel,
    output logic        [19:0] row_m_row [16],
    output logic signed [6:0]  row_s_row [16]
);
    typedef enum logic [2:0] {IDLE, ROW_HDR, ROW_BEAT, COL_HDR, COL_BEAT, WAIT_A} state_t;
    state_t state;

    logic [K_W-1:0] k_q, k_cnt;
    logic [3:0]     mt_q, batch_q, batch_cnt;
    logic [6:0]     nt_q, ct_cnt;
    logic [RT_W:0]  rt_cnt;
    logic [2:0]     hdr_cnt;
    logic [511:0]   row_hdr;                 // 4 header beats of a ROW packet

    // row scale table: one 512-bit word per row tile (distributed RAM)
    (* ram_style = "distributed" *) logic [511:0] row_table [MT_MAX];

    logic take;
    assign take = s_tvalid && s_tready;

    // last beat of the ROW section / of the job
    logic last_row_beat, last_job_beat;
    assign last_row_beat = (state == ROW_BEAT) && (k_cnt == k_q - 1) && (rt_cnt == mt_q - 1);
    assign last_job_beat = (state == COL_BEAT) && (k_cnt == k_q - 1) && (ct_cnt == nt_q - 1)
                           && (batch_cnt == batch_q - 1);

    always_comb begin
        case (state)
            ROW_HDR, ROW_BEAT: s_tready = 1'b1;
            COL_HDR, COL_BEAT: s_tready = b_bank_ready;
            default:           s_tready = 1'b0;      // IDLE, WAIT_A
        endcase
    end
    assign busy = (state != IDLE);

    // write ports (combinational from the taken beat)
    assign a_wr_en   = take && (state == ROW_BEAT);
    assign a_wr_addr = AA_W'(rt_cnt[RT_W-1:0] * K_MAX + k_cnt);
    assign a_wr_data = s_tdata;
    assign b_wr_en   = take && (state == COL_HDR || state == COL_BEAT);
    assign b_wr_addr = (state == COL_HDR) ? BA_W'(K_MAX + hdr_cnt) : BA_W'(k_cnt);
    assign b_wr_data = s_tdata;
    assign b_commit  = take && (state == COL_BEAT) && (k_cnt == k_q - 1);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state     <= IDLE;
            a_ready   <= 1'b0;
            proto_err <= 1'b0;
            {k_q, mt_q, nt_q, batch_q, k_cnt, rt_cnt, ct_cnt, hdr_cnt, batch_cnt} <= '0;
        end
        else begin
            if (a_release) begin
                a_ready <= 1'b0;
            end
            case (state)
                IDLE: if (start) begin
                    k_q <= dim_k; mt_q <= dim_mt; nt_q <= dim_nt; batch_q <= dim_batch;
                    batch_cnt <= '0; rt_cnt <= '0; ct_cnt <= '0; hdr_cnt <= '0; k_cnt <= '0;
                    proto_err <= 1'b0;
                    a_ready   <= 1'b0;
                    state     <= ROW_HDR;
                end
                WAIT_A: if (!a_ready || a_release) begin
                    state <= ROW_HDR;
                end
                ROW_HDR: if (take) begin
                    if (s_tlast) begin
                        proto_err <= 1'b1;
                    end
                    hdr_cnt <= hdr_cnt + 1'b1;
                    if (hdr_cnt == 3) begin hdr_cnt <= '0; k_cnt <= '0; state <= ROW_BEAT; end
                end
                ROW_BEAT: if (take) begin
                    if (s_tlast && !last_row_beat) begin
                        proto_err <= 1'b1;
                    end
                    k_cnt <= k_cnt + 1'b1;
                    if (k_cnt == k_q - 1) begin
                        k_cnt <= '0;
                        if (rt_cnt == mt_q - 1) begin
                            rt_cnt  <= '0;
                            a_ready <= 1'b1;
                            state   <= COL_HDR;
                        end
                        else begin
                            rt_cnt <= rt_cnt + 1'b1;
                            state  <= ROW_HDR;
                        end
                    end
                end
                COL_HDR: if (take) begin
                    if (s_tlast) begin
                        proto_err <= 1'b1;
                    end
                    hdr_cnt <= hdr_cnt + 1'b1;
                    if (hdr_cnt == 5) begin hdr_cnt <= '0; k_cnt <= '0; state <= COL_BEAT; end
                end
                COL_BEAT: if (take) begin
                    if (s_tlast != last_job_beat) begin
                        proto_err <= 1'b1;
                    end
                    k_cnt <= k_cnt + 1'b1;
                    if (k_cnt == k_q - 1) begin
                        k_cnt <= '0;
                        if (ct_cnt == nt_q - 1) begin
                            ct_cnt <= '0;
                            if (batch_cnt == batch_q - 1) begin
                                state <= IDLE;
                            end else begin
                                batch_cnt <= batch_cnt + 1'b1;
                                state     <= WAIT_A;
                            end
                        end
                        else begin
                            ct_cnt <= ct_cnt + 1'b1;
                            state  <= COL_HDR;
                        end
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end

    // row header: collect 4 beats, write the table on the 4th
    always_ff @(posedge clk) begin
        if (take && state == ROW_HDR) begin
            row_hdr[hdr_cnt * 128 +: 128] <= s_tdata;
            if (hdr_cnt == 3) begin
                row_table[rt_cnt[RT_W-1:0]] <= {s_tdata, row_hdr[383:0]};
            end
        end
    end

    // row table read: word i = {5'b0, s_row[6:0], m_row[19:0]}
    for (genvar i = 0; i < 16; i++) begin : row_field
        assign row_m_row[i] = row_table[row_sel][32*i +: 20];
        assign row_s_row[i] = row_table[row_sel][32*i + 20 +: 7];
    end
endmodule
