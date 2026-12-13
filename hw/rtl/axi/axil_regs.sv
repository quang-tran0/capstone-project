`timescale 1ns/1ps

// AXI4-Lite slave with the job registers of tpu_top (spec, chapter Register Description).
//
//   0x00 CTRL    RW      [2] IRQ_EN, [1] SOFT_RESET (self-clearing), [0] START (self-clearing)
//   0x04 STATUS  RO/W1C  [3] PROTO_ERR, [2] OVERFLOW, [1] DONE (W1C), [0] BUSY (RO)
//   0x08 DIM_K   RW      [10:0]  K, writable only while BUSY = 0
//   0x0C DIM_MT  RW      [3:0]   MT, idem
//   0x10 DIM_NT  RW      [6:0]   NT, idem
//   0x14 BATCH   RW      [3:0]   BATCH, idem
//   0x18 CYCLES  RO      cycles from START to DONE of the last job
//   0x1C VERSION RO      VERSION parameter
//   0x20 OP      RW      [2:0]   operator of the next job (0 GEMM, 1..4 op_engine), idem
//   0x24 OP_LEN  RW      [10:0]  row length of an operator job, idem
//   0x28 OP_ROWS RW      [15:0]  rows of an operator job, idem
//
// One write and one read are handled at a time. A write is done when both its address
// and its data have arrived (in any order); the response follows one cycle later. A read
// answers one cycle after its address. Responses are always OKAY; unmapped addresses read
// as 0 and ignore writes. wstrb selects the bytes written to the RW fields; START and
// SOFT_RESET act when byte 0 is written. Writing START while BUSY = 1 is ignored.
//
// STATUS flags are set by one-cycle pulses (done, overflow) or by the rising edge of
// proto_err (the loader holds it until the next start), and cleared by writing 1.
// irq = DONE and IRQ_EN.
//
// Spec: docs/hw/axil_regs.md (AX1-AX8).
module axil_regs #(
    parameter logic [31:0] VERSION = 32'h0001_0000
) (
    input  logic        clk,
    input  logic        rst_n,

    // AXI4-Lite slave
    input  logic [5:0]  s_axil_awaddr,
    input  logic        s_axil_awvalid,
    output logic        s_axil_awready,
    input  logic [31:0] s_axil_wdata,
    input  logic [3:0]  s_axil_wstrb,
    input  logic        s_axil_wvalid,
    output logic        s_axil_wready,
    output logic [1:0]  s_axil_bresp,
    output logic        s_axil_bvalid,
    input  logic        s_axil_bready,
    input  logic [5:0]  s_axil_araddr,
    input  logic        s_axil_arvalid,
    output logic        s_axil_arready,
    output logic [31:0] s_axil_rdata,
    output logic [1:0]  s_axil_rresp,
    output logic        s_axil_rvalid,
    input  logic        s_axil_rready,

    // job
    output logic        start,          // one cycle
    output logic        soft_reset,     // one cycle
    output logic [10:0] dim_k,
    output logic [3:0]  dim_mt,
    output logic [6:0]  dim_nt,
    output logic [3:0]  dim_batch,
    output logic [2:0]  op,
    output logic [10:0] op_len,
    output logic [15:0] op_rows,
    input  logic        busy,
    input  logic        done,           // one cycle
    input  logic        overflow,       // one cycle
    input  logic        proto_err,      // level
    output logic        irq
);
    // ---------------- write channel ----------------
    logic        aw_full, w_full;
    logic [3:0]  aw_word;
    logic [31:0] w_data;
    logic [3:0]  w_strb;
    logic        wr;

    assign s_axil_awready = !aw_full;
    assign s_axil_wready  = !w_full;
    assign s_axil_bresp   = 2'b00;
    assign wr             = aw_full && w_full && !s_axil_bvalid;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            aw_full       <= 1'b0;
            w_full        <= 1'b0;
            s_axil_bvalid <= 1'b0;
            aw_word       <= '0;
            w_data        <= '0;
            w_strb        <= '0;
        end
        else begin
            if (s_axil_awvalid && s_axil_awready) begin
                aw_full <= 1'b1;
                aw_word <= s_axil_awaddr[5:2];
            end
            if (s_axil_wvalid && s_axil_wready) begin
                w_full <= 1'b1;
                w_data <= s_axil_wdata;
                w_strb <= s_axil_wstrb;
            end
            if (wr) begin
                aw_full       <= 1'b0;
                w_full        <= 1'b0;
                s_axil_bvalid <= 1'b1;
            end
            else if (s_axil_bvalid && s_axil_bready)
                s_axil_bvalid <= 1'b0;
        end
    end

    // byte-masked write data
    logic [31:0] mask;
    always_comb for (int b = 0; b < 4; b++) mask[8*b +: 8] = {8{w_strb[b]}};

    // ---------------- registers ----------------
    logic irq_en, st_done, st_ovf, st_perr, perr_q;
    logic [31:0] cycles;
    logic wr_ctrl, wr_status, wr_dim;
    assign wr_ctrl   = wr && aw_word == 4'h0;
    assign wr_status = wr && aw_word == 4'h1;
    assign wr_dim    = wr && !busy;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            irq_en     <= 1'b0;
            start      <= 1'b0;
            soft_reset <= 1'b0;
            st_done    <= 1'b0;
            st_ovf     <= 1'b0;
            st_perr    <= 1'b0;
            perr_q     <= 1'b0;
            cycles     <= '0;
            {dim_k, dim_mt, dim_nt, dim_batch} <= '0;
            {op, op_len, op_rows} <= '0;
        end
        else begin
            start      <= wr_ctrl && w_strb[0] && w_data[0] && !busy;
            soft_reset <= wr_ctrl && w_strb[0] && w_data[1];
            if (wr_ctrl && w_strb[0]) irq_en <= w_data[2];

            perr_q <= proto_err;
            // set wins over clear
            if (wr_status && w_strb[0]) begin
                if (w_data[1]) st_done <= 1'b0;
                if (w_data[2]) st_ovf  <= 1'b0;
                if (w_data[3]) st_perr <= 1'b0;
            end
            if (done)                 st_done <= 1'b1;
            if (overflow)             st_ovf  <= 1'b1;
            if (proto_err && !perr_q) st_perr <= 1'b1;

            if (wr_dim) case (aw_word)
                4'h2: dim_k     <= (dim_k     & ~mask[10:0]) | (w_data[10:0] & mask[10:0]);
                4'h3: dim_mt    <= (dim_mt    & ~mask[3:0])  | (w_data[3:0]  & mask[3:0]);
                4'h4: dim_nt    <= (dim_nt    & ~mask[6:0])  | (w_data[6:0]  & mask[6:0]);
                4'h5: dim_batch <= (dim_batch & ~mask[3:0])  | (w_data[3:0]  & mask[3:0]);
                4'h8: op        <= (op        & ~mask[2:0])  | (w_data[2:0]  & mask[2:0]);
                4'h9: op_len    <= (op_len    & ~mask[10:0]) | (w_data[10:0] & mask[10:0]);
                4'hA: op_rows   <= (op_rows   & ~mask[15:0]) | (w_data[15:0] & mask[15:0]);
                default: ;
            endcase

            // cycles from START to DONE: cleared with the start pulse, counts while busy
            if (start)     cycles <= 32'd1;
            else if (busy) cycles <= cycles + 1'b1;
        end
    end

    assign irq = st_done && irq_en;

    // ---------------- read channel ----------------
    assign s_axil_arready = !s_axil_rvalid;
    assign s_axil_rresp   = 2'b00;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            s_axil_rvalid <= 1'b0;
            s_axil_rdata  <= '0;
        end
        else if (s_axil_arvalid && s_axil_arready) begin
            s_axil_rvalid <= 1'b1;
            case (s_axil_araddr[5:2])
                4'h0:    s_axil_rdata <= {29'b0, irq_en, 2'b00};
                4'h1:    s_axil_rdata <= {28'b0, st_perr, st_ovf, st_done, busy};
                4'h2:    s_axil_rdata <= {21'b0, dim_k};
                4'h3:    s_axil_rdata <= {28'b0, dim_mt};
                4'h4:    s_axil_rdata <= {25'b0, dim_nt};
                4'h5:    s_axil_rdata <= {28'b0, dim_batch};
                4'h6:    s_axil_rdata <= cycles;
                4'h7:    s_axil_rdata <= VERSION;
                4'h8:    s_axil_rdata <= {29'b0, op};
                4'h9:    s_axil_rdata <= {21'b0, op_len};
                4'hA:    s_axil_rdata <= {16'b0, op_rows};
                default: s_axil_rdata <= '0;
            endcase
        end
        else if (s_axil_rready)
            s_axil_rvalid <= 1'b0;
    end
endmodule
