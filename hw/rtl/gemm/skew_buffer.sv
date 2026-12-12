`timescale 1ns/1ps

// Skews one edge vector of the systolic array: lane i is delayed by exactly i
// enabled steps, so a beat that holds A[0..LANES-1, k] (or B[k, 0..LANES-1])
// leaves lane i at step k+i, as systolic_array expects.
//
//   - Lane 0 is a wire (no delay). Lanes 1..LANES-1 end in a register.
//   - The shift registers advance only when step_en = 1 (same step as the
//     array); during a stall the source must hold lane 0, like the PE inputs.
//   - The valid bit travels with the data. Reset clears the delayed valids;
//     data stages are not reset (they map to SRLs).
//
// Spec: docs/hw/skew_buffer.md (SK1-SK6).
module skew_buffer #(
    parameter int LANES = 16,
    parameter int WIDTH = 8
) (
    input  logic             clk,
    input  logic             rst_n,
    input  logic             step_en,

    input  wire  [WIDTH-1:0] in_data  [LANES],
    input  logic [LANES-1:0] in_valid,

    output wire  [WIDTH-1:0] out_data [LANES],
    output logic [LANES-1:0] out_valid
);
    for (genvar i = 0; i < LANES; i++) begin : lane
        if (i == 0) begin : direct
            assign out_data[0]  = in_data[0];
            assign out_valid[0] = in_valid[0];
        end
        else begin : delay
            // Stage 0 takes the input, stage i-1 drives the output.
            // srl_reg: SRL chain with a register at its end, so the array
            // input comes from a flip-flop.
            (* srl_style = "srl_reg" *) logic [WIDTH-1:0] data_q [i];
            logic valid_q [i];

            always_ff @(posedge clk) begin
                if (step_en) begin
                    data_q[0] <= in_data[i];
                    for (int s = 1; s < i; s++) begin
                        data_q[s] <= data_q[s-1];
                    end
                end
            end

            always_ff @(posedge clk) begin
                if (!rst_n) begin
                    for (int s = 0; s < i; s++) begin
                        valid_q[s] <= 1'b0;
                    end
                end
                else if (step_en) begin
                    valid_q[0] <= in_valid[i];
                    for (int s = 1; s < i; s++) begin
                        valid_q[s] <= valid_q[s-1];
                    end
                end
            end

            assign out_data[i]  = data_q[i-1];
            assign out_valid[i] = valid_q[i-1];
        end
    end
endmodule
