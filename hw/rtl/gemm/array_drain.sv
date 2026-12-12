`timescale 1ns/1ps

// Reads the accumulators of the systolic array one row per cycle after a tile
// and presents them on a valid/ready interface (to the rescale units).
//
//   - start (while idle) begins a drain. busy = 1 until the last row has been
//     copied into the output register; while busy the array must hold its
//     accumulators (step_en = 0, no acc_clear). busy falls at the edge that
//     copies row ROWS-1, so the next tile may clear the array right away.
//   - A row is copied when the output register is empty or being emptied
//     (out_ready), so with out_ready = 1 a tile drains in ROWS cycles after
//     the start edge, one row per cycle, rows in order 0 .. ROWS-1.
//   - out_data / out_row / out_last hold while out_valid = 1 and out_ready = 0.
//   - start while busy is ignored.
//
// Spec: docs/hw/array_drain.md (DR1-DR7).
module array_drain #(
    parameter int ROWS      = 16,
    parameter int COLS      = 16,
    parameter int ACC_WIDTH = 32,
    localparam int ROW_W    = (ROWS > 1) ? $clog2(ROWS) : 1
) (
    input  logic                        clk,
    input  logic                        rst_n,

    input  logic                        start,
    output logic                        busy,
    input  wire  signed [ACC_WIDTH-1:0] acc_in [ROWS][COLS],

    output logic                        out_valid,
    input  logic                        out_ready,
    output logic signed [ACC_WIDTH-1:0] out_data [COLS],
    output logic [ROW_W-1:0]            out_row,
    output logic                        out_last
);
    logic [ROW_W-1:0] row;          // next row to copy
    logic             load;         // copy acc_in[row] at this edge

    assign load = busy && (!out_valid || out_ready);

    // Control
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            busy      <= 1'b0;
            row       <= '0;
            out_valid <= 1'b0;
        end
        else begin
            if (!busy && start) begin
                busy <= 1'b1;
                row  <= '0;
            end
            else if (load) begin
                if (row == ROW_W'(ROWS-1)) begin
                    busy <= 1'b0;
                end else begin
                    row <= row + 1'b1;
                end
            end

            if (load) begin
                out_valid <= 1'b1;
            end else if (out_ready) begin
                out_valid <= 1'b0;
            end
        end
    end

    // Data: 16:1 row multiplexer into the output register (not reset).
    always_ff @(posedge clk) begin
        if (load) begin
            for (int c = 0; c < COLS; c++) begin
                out_data[c] <= acc_in[row][c];
            end
            out_row  <= row;
            out_last <= (row == ROW_W'(ROWS-1));
        end
    end
endmodule
