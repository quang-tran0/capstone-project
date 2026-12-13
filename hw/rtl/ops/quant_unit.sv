`timescale 1ns/1ps

// Quantize: INT8 codes of a row of Q.16 values with one scale m * 2**-n per row
// (utils/int_quantize.py quantize with ScaleFormat.from_peak, bit-exact):
//
//   peak   = max |x|
//   scaled = peak * 132105                         132105 = ceil(2**24 / 127)
//   n      = largest k in [0, 31] with scaled <= 127 * 2**(40 - k)
//   m      = ceil(scaled / 2**(40 - n));  m = 0 (peak = 0) -> m = 1, n = 31
//   code   = clip(rshift(x * R[m], 38 - n), -127, 127)     R[m] = round(2**22 / m)
//
// No n fits when peak > about 1.06e9 (16 200 in Q.16): the overflow pulse is given and
// the codes are not specified.
//
// Rows come in through an op_row_buffer (max and min give the peak). Per row the unit
//   SCALE  derives m, n and R[m] from the peak (9 cycles) and queues the trailer {m, n};
//          it runs one row ahead, on the bank committed after the one being read,
//   PASS   reads the row once, one beat per cycle, through the code pipeline:
//          read (2) - x * R[m] (2, DSP) - rounding - shift - clip - pack
// Four codes per cycle are packed into 16-byte beats. The output of a row is ceil(len/16)
// code beats (code j in byte j % 16 of beat j / 16, padding bytes 0), then one trailer
// beat: lane 0 = m, lane 1 = n. The SCALE of the next row overlaps the PASS of this one.
// Code beats are queued in a FIFO with credit, so the pipeline never stops.
//
// Spec: docs/hw/op_engine.md (Quantize Unit, QU1-QU6).
module quant_unit #(
    parameter int LEN_MAX    = 1536,
    parameter int FIFO_DEPTH = 32,
    localparam int BEATS     = (LEN_MAX + 3) / 4,
    localparam int AW        = (BEATS > 1) ? $clog2(BEATS) : 1
) (
    input  logic         clk,
    input  logic         rst_n,
    input  logic [10:0]  len,           // 1..LEN_MAX, constant during a job

    input  logic         in_valid,
    output logic         in_ready,
    input  logic [127:0] in_data,

    output logic         out_valid,
    input  logic         out_ready,
    output logic [127:0] out_data,
    output logic         overflow       // one cycle per row whose peak is too large
);
    import ops_lut_pkg::*;

    localparam int CW = $clog2(FIFO_DEPTH + 1);

    // ---------------- row buffer ----------------
    logic               rd_en, rd_release;
    logic [AW-1:0]      rd_addr;
    logic [127:0]       rd_data;
    logic               sc_bank, st_full;
    logic signed [31:0] st_max, st_min;

    op_row_buffer #(.LEN_MAX(LEN_MAX), .SUM_W(44)) u_buf (
        .clk, .rst_n, .len,
        .in_valid, .in_ready, .in_data,
        .rd_avail(), .rd_sum(), .rd_max(), .rd_min(),
        .rd_en, .rd_addr, .rd_data, .rd_release,
        .st_sel(sc_bank), .st_full, .st_max, .st_min
    );

    // ---------------- geometry ----------------
    logic [AW:0]  last_beat;
    logic [2:0]   last_lanes;
    logic [9:0]   code_beats;           // ceil(len / 16)
    assign last_beat  = (AW+1)'((len + 11'd3) >> 2) - 1'b1;
    assign last_lanes = (len[1:0] == 2'd0) ? 3'd4 : {1'b0, len[1:0]};
    assign code_beats = 10'((len + 11'd15) >> 4);

    // ---------------- scale engine ----------------
    // Works on the banks in commit order (sc_bank) and may run one row ahead of the pass:
    // its result waits in the hold registers (held) until the pass takes it.
    logic        sc_busy, held, sc_go, trl_full, trl_wr, pass_go;
    logic [3:0]  step;
    logic [32:0] peak;
    (* use_dsp = "yes" *) logic [50:0] scaled_a, scaled;
    logic [31:0] fits;
    logic [4:0]  degree;
    logic [5:0]  sh;
    logic        bad;
    logic [50:0] up;
    logic [6:0]  m_q;
    logic [4:0]  n_q;
    logic [23:0] recip_h;                // R[m], 23 bits, positive
    logic [5:0]  s_h;                    // 38 - n

    assign sc_go  = !sc_busy && !held && st_full && !trl_full;
    assign trl_wr = sc_busy && (step == 4'd8);

    always_ff @(posedge clk) begin
        if (sc_busy) begin
            case (step)
                4'd0: peak <= (st_max >= -33'(st_min)) ? 33'(st_max) : 33'(-33'(st_min));
                4'd1: scaled_a <= peak * 51'd132105;
                4'd2: scaled   <= scaled_a;
                4'd3: for (int k = 0; k < 32; k++)
                          fits[k] <= scaled <= (51'd127 << (40 - k));
                4'd4: begin
                    degree <= '0;
                    for (int k = 0; k < 32; k++) if (fits[k]) degree <= 5'(k);
                    bad <= !fits[0];
                end
                4'd5: sh <= 6'd40 - 6'(degree);
                4'd6: up <= scaled + (51'd1 << sh) - 51'd1;
                4'd7: begin
                    if ((up >> sh) == 0) begin
                        m_q <= 7'd1;
                        n_q <= 5'd31;
                    end
                    else begin
                        m_q <= 7'(up >> sh);
                        n_q <= degree;
                    end
                end
                4'd8: begin
                    recip_h <= 24'(recip_m_rom(m_q));
                    s_h     <= 6'd38 - 6'(n_q);
                end
                default: ;
            endcase
        end
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            sc_busy  <= 1'b0;
            sc_bank  <= 1'b0;
            held     <= 1'b0;
            step     <= '0;
            overflow <= 1'b0;
        end
        else begin
            overflow <= sc_busy && (step == 4'd5) && bad;
            if (sc_go) begin
                sc_busy <= 1'b1;
                step    <= '0;
            end
            else if (sc_busy) begin
                step <= step + 1'b1;
                if (step == 4'd8) begin
                    sc_busy <= 1'b0;
                    sc_bank <= !sc_bank;
                end
            end
            // set at the end of a scale, cleared when the pass takes it (never both)
            if (trl_wr)       held <= 1'b1;
            else if (pass_go) held <= 1'b0;
        end
    end

    // ---------------- pass engine ----------------
    logic        passing, issue, code_pop;
    logic [AW:0] beat;
    logic [23:0] recip;
    logic [5:0]  s_q;
    logic [CW-1:0] cused;                // code beats reserved: in flight + in the FIFO

    assign pass_go    = !passing && held;
    assign issue      = passing && (cused < CW'(FIFO_DEPTH));
    assign rd_en      = issue;
    assign rd_addr    = beat[AW-1:0];
    assign rd_release = issue && (beat == last_beat);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            passing <= 1'b0;
            beat    <= '0;
        end
        else if (pass_go) begin
            passing <= 1'b1;
            beat    <= '0;
        end
        else if (issue) begin
            beat <= beat + 1'b1;
            if (beat == last_beat) passing <= 1'b0;
        end
    end
    // recip and s travel with the data, so a new row may start right after the last issue
    always_ff @(posedge clk) if (pass_go) {recip, s_q} <= {recip_h, s_h};



    // ---------------- code pipeline ----------------
    // tags: valid, beat % 4, last beat of the row, shift
    localparam int PL = 8;               // issue = stage 0 ... pack = stage 8
    logic [PL:0]   tv;
    logic [1:0]    tq   [PL+1];
    logic          tl   [PL+1];
    logic [5:0]    ts   [PL+1];
    logic [23:0]   tr   [2];

    always_ff @(posedge clk) begin
        if (!rst_n) tv <= '0;
        else        tv <= {tv[PL-1:0], issue};
    end
    always_ff @(posedge clk) begin
        tq[0] <= beat[1:0];
        tl[0] <= (beat == last_beat);
        ts[0] <= s_q;
        tr[0] <= recip;
        tr[1] <= tr[0];
        for (int i = 1; i <= PL; i++) begin
            tq[i] <= tq[i-1];
            tl[i] <= tl[i-1];
            ts[i] <= ts[i-1];
        end
    end
    // stage index i: the tag registered i cycles after the issue cycle sits in tq[i-1]
    // stage 2 = rd_data valid (tags in [1])

    logic signed [7:0] code7 [4];
    for (genvar l = 0; l < 4; l++) begin : lane
        (* use_dsp = "yes" *) logic signed [55:0] p3, p4;
        logic signed [55:0] r5, c6;
        logic               mask3, mask4, mask5, mask6;
        always_ff @(posedge clk) begin
            // 3: x * R[m]
            p3    <= $signed(rd_data[32*l +: 32]) * $signed({1'b0, tr[1]});
            mask3 <= !tl[1] || (l < last_lanes);
            // 4
            p4    <= p3;
            mask4 <= mask3;
            // 5: + 2**(s-1), s >= 7
            r5    <= p4 + (56'sd1 <<< (ts[3] - 6'd1));
            mask5 <= mask4;
            // 6: >>> s
            c6    <= r5 >>> ts[4];
            mask6 <= mask5;
            // 7: clip
            code7[l] <= !mask6         ? 8'sd0 :
                        (c6 > 56'sd127)  ? 8'sd127 :
                        (c6 < -56'sd127) ? -8'sd127 : 8'(c6);
        end
    end

    // 8: pack four codes per cycle into 16-byte beats
    logic [127:0] pack, pack_nxt;
    logic         code_wr;
    always_comb begin
        pack_nxt = (tq[6] == 2'd0) ? '0 : pack;
        for (int l = 0; l < 4; l++) pack_nxt[8*(4*tq[6] + l) +: 8] = code7[l];
    end
    assign code_wr = tv[6] && (tq[6] == 2'd3 || tl[6]);
    always_ff @(posedge clk) if (tv[6]) pack <= pack_nxt;

    // credit: reserve one code beat at the issue that completes it
    always_ff @(posedge clk) begin
        if (!rst_n) cused <= '0;
        else cused <= cused + CW'(issue && (beat[1:0] == 2'd3 || beat == last_beat))
                            - CW'(code_pop);
    end

    // ---------------- FIFOs and output order ----------------
    logic         code_empty, trl_empty, trl_pop;
    logic [127:0] code_head;
    logic [11:0]  trl_head;
    logic [9:0]   out_beat;
    logic         in_trailer;

    sync_fifo #(.DATA_WIDTH(128), .DEPTH(FIFO_DEPTH)) u_codes (
        .clk, .rst_n,
        .wr_en(code_wr), .wr_data(pack_nxt),
        .rd_en(code_pop), .rd_data(code_head),
        .full(), .empty(code_empty), .level()
    );

    sync_fifo #(.DATA_WIDTH(12), .DEPTH(2)) u_trailer (
        .clk, .rst_n,
        .wr_en(trl_wr), .wr_data({m_q, n_q}),
        .rd_en(trl_pop), .rd_data(trl_head),
        .full(trl_full), .empty(trl_empty), .level()
    );

    assign in_trailer = (out_beat == code_beats);
    assign out_valid  = in_trailer ? !trl_empty : !code_empty;
    assign out_data   = in_trailer ? {64'd0, 27'd0, trl_head[4:0], 25'd0, trl_head[11:5]}
                                   : code_head;
    assign code_pop   = out_ready && !in_trailer && !code_empty;
    assign trl_pop    = out_ready && in_trailer && !trl_empty;

    always_ff @(posedge clk) begin
        if (!rst_n)       out_beat <= '0;
        else if (trl_pop) out_beat <= '0;
        else if (code_pop) out_beat <= out_beat + 1'b1;
    end
endmodule
