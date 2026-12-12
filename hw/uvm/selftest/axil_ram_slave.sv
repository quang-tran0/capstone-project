`timescale 1ns/1ps

// Behavioural AXI4-Lite slave for the agent self-test: a RAM of WORDS 32-bit
// words with byte strobes. Addresses past the RAM answer SLVERR (reads return
// 0xDEADBEEF). READY and response delays are random (0..MAX_DELAY cycles), and
// AW and W are accepted independently, so the master sees every ordering.
// Simulation only.
module axil_ram_slave #(
    parameter int WORDS     = 1024,
    parameter int MAX_DELAY = 3
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] awaddr,
    input  logic        awvalid,
    output logic        awready,
    input  logic [31:0] wdata,
    input  logic [3:0]  wstrb,
    input  logic        wvalid,
    output logic        wready,
    output logic [1:0]  bresp,
    output logic        bvalid,
    input  logic        bready,
    input  logic [31:0] araddr,
    input  logic        arvalid,
    output logic        arready,
    output logic [31:0] rdata,
    output logic [1:0]  rresp,
    output logic        rvalid,
    input  logic        rready
);
    localparam logic [1:0] OKAY = 2'b00, SLVERR = 2'b10;

    logic [31:0] mem [WORDS];

    // Write side: hold the accepted address and data until both are in.
    logic        have_aw, have_w;
    logic [31:0] aw_addr_q, w_data_q;
    logic [3:0]  w_strb_q;
    int          aw_wait, w_wait, b_wait, ar_wait, r_wait;

    function automatic int rnd();
        return $urandom_range(MAX_DELAY);
    endfunction

    function automatic bit in_range(logic [31:0] addr);
        return addr[31:2] < WORDS;
    endfunction

    initial foreach (mem[i]) mem[i] = '0;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            awready <= 1'b0;
            wready  <= 1'b0;
            bvalid  <= 1'b0;
            bresp   <= OKAY;
            have_aw <= 1'b0;
            have_w  <= 1'b0;
            aw_wait <= rnd();
            w_wait  <= rnd();
            b_wait  <= rnd();
        end else begin
            // AW: READY after a random wait, one-cycle pulse.
            awready <= 1'b0;
            if (awvalid && !awready && !have_aw) begin
                if (aw_wait == 0) begin
                    awready   <= 1'b1;
                    aw_addr_q <= awaddr;
                    have_aw   <= 1'b1;
                    aw_wait   <= rnd();
                end else aw_wait <= aw_wait - 1;
            end
            // W: same, independently of AW.
            wready <= 1'b0;
            if (wvalid && !wready && !have_w) begin
                if (w_wait == 0) begin
                    wready   <= 1'b1;
                    w_data_q <= wdata;
                    w_strb_q <= wstrb;
                    have_w   <= 1'b1;
                    w_wait   <= rnd();
                end else w_wait <= w_wait - 1;
            end
            // B: once both are in, after a random wait; hold until BREADY.
            if (bvalid) begin
                if (bready) begin
                    bvalid  <= 1'b0;
                    have_aw <= 1'b0;
                    have_w  <= 1'b0;
                end
            end else if (have_aw && have_w) begin
                if (b_wait == 0) begin
                    if (in_range(aw_addr_q)) begin
                        for (int b = 0; b < 4; b++)
                            if (w_strb_q[b]) mem[aw_addr_q[31:2]][8*b +: 8] <= w_data_q[8*b +: 8];
                        bresp <= OKAY;
                    end else bresp <= SLVERR;
                    bvalid <= 1'b1;
                    b_wait <= rnd();
                end else b_wait <= b_wait - 1;
            end
        end
    end

    // Read side: ARREADY after a random wait, then R after another one.
    logic        have_ar;
    logic [31:0] ar_addr_q;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            arready <= 1'b0;
            rvalid  <= 1'b0;
            rresp   <= OKAY;
            rdata   <= '0;
            have_ar <= 1'b0;
            ar_wait <= rnd();
            r_wait  <= rnd();
        end else begin
            arready <= 1'b0;
            if (arvalid && !arready && !have_ar) begin
                if (ar_wait == 0) begin
                    arready   <= 1'b1;
                    ar_addr_q <= araddr;
                    have_ar   <= 1'b1;
                    ar_wait   <= rnd();
                end else ar_wait <= ar_wait - 1;
            end
            if (rvalid) begin
                if (rready) begin
                    rvalid  <= 1'b0;
                    have_ar <= 1'b0;
                end
            end else if (have_ar) begin
                if (r_wait == 0) begin
                    if (in_range(ar_addr_q)) begin
                        rdata <= mem[ar_addr_q[31:2]];
                        rresp <= OKAY;
                    end else begin
                        rdata <= 32'hDEAD_BEEF;
                        rresp <= SLVERR;
                    end
                    rvalid <= 1'b1;
                    r_wait <= rnd();
                end else r_wait <= r_wait - 1;
            end
        end
    end
endmodule
