// PE helpers: reference model and one-cycle driver. Spec: docs/hw/pe.md (R1-R9).
// Inputs change on the falling edge; outputs are checked 1 ns after the rising edge.

// What the PE must hold after each rising edge.
logic signed [ACC_WIDTH-1:0] pe_ref_acc = 0;
logic signed [A_WIDTH-1:0]   pe_ref_a = 0;
logic signed [B_WIDTH-1:0]   pe_ref_b = 0;
logic                        pe_ref_av = 0, pe_ref_bv = 0;
bit                          pe_data_known = 0;  // a_out/b_out are not reset (R1)

task automatic pe_check();
    if (pe_acc_out !== pe_ref_acc)
        tb_error($sformatf("acc_out = %0d, expected %0d", pe_acc_out, pe_ref_acc));
    if (pe_a_valid_out !== pe_ref_av || pe_b_valid_out !== pe_ref_bv)
        tb_error($sformatf("valid_out = %b%b, expected %b%b",
                           pe_a_valid_out, pe_b_valid_out, pe_ref_av, pe_ref_bv));
    if (pe_data_known && (pe_a_out !== pe_ref_a || pe_b_out !== pe_ref_b))
        tb_error($sformatf("a_out/b_out = %0d/%0d, expected %0d/%0d",
                           pe_a_out, pe_b_out, pe_ref_a, pe_ref_b));
endtask

// One clock cycle: drive the inputs, update the model, check after the edge.
// rst = 1 asserts reset (rst_n = 0) for this cycle.
task automatic pe_step(input bit rst, en, clr, input int a, b, input bit av, bv);
    logic signed [A_WIDTH-1:0] a_s;
    logic signed [B_WIDTH-1:0] b_s;
    a_s = a;
    b_s = b;

    @(negedge clk);
    pe_rst_n      = !rst;
    pe_step_en    = en;
    pe_acc_clear  = clr;
    pe_a_in       = a_s;
    pe_b_in       = b_s;
    pe_a_valid_in = av;
    pe_b_valid_in = bv;

    // Accumulator: reset > clear > MAC > hold (R1, R7, R6, R2, R3).
    // The product is signed and the sum wraps at ACC_WIDTH bits (R8, R9).
    if (rst)                 pe_ref_acc = 0;
    else if (clr)            pe_ref_acc = 0;
    else if (en && av && bv) pe_ref_acc = pe_ref_acc + a_s * b_s;

    // Forwarding: valids reset, data held; moves only when step_en (R1, R4, R5).
    if (rst) begin
        pe_ref_av = 0;
        pe_ref_bv = 0;
    end else if (en) begin
        pe_ref_a      = a_s;
        pe_ref_b      = b_s;
        pe_ref_av     = av;
        pe_ref_bv     = bv;
        pe_data_known = 1;
    end

    @(posedge clk);
    #1;
    pe_check();
endtask

// Every PE test starts from reset.
task automatic pe_reset();
    pe_step(1, 0, 0, 0, 0, 0, 0);
endtask

// Random INT8 operand; one time in five an edge value.
function automatic int pe_pick();
    if ($urandom_range(0, 4) == 0) begin
        case ($urandom_range(0, 5))
            0: return -128;
            1: return -127;
            2: return -1;
            3: return 0;
            4: return 1;
            default: return 127;
        endcase
    end
    return int'($urandom_range(0, 255)) - 128;
endfunction
