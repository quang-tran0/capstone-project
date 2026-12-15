// skew_buffer helpers. Requirements SK1-SK6: docs/hw/skew_buffer.md.
//
// Reference model: the list of beats accepted at enabled steps since the last
// reset (newest first). After an enabled edge, lane i (i >= 1) must show the
// beat accepted i edges ago; with fewer than i beats since reset its valid
// must be 0 and its data is not checked. Lane 0 always equals the input.
// Inputs change on the falling edge; outputs are checked 1 ns after the rising
// edge, and lane 0 is also checked before it.

typedef struct {
    logic [SKEW_WIDTH-1:0] data [SKEW_LANES];
    logic [SKEW_LANES-1:0] valid;
} skew_beat_t;

skew_beat_t skew_history [$];   // [0] = newest accepted beat
int         skew_beat_count;    // beats driven so far, for pattern data

// Lane 0 is a wire (SK5): it follows the input at all times.
task automatic skew_check_lane0(input string when_text);
    if (skew_out_data[0] !== skew_in_data[0] || skew_out_valid[0] !== skew_in_valid[0])
        tb_error($sformatf("%s lane 0: got %h/%b expected %h/%b", when_text,
                           skew_out_data[0], skew_out_valid[0],
                           skew_in_data[0], skew_in_valid[0]));
endtask

task automatic skew_check_outputs(input string when_text);
    skew_check_lane0(when_text);
    for (int i = 1; i < SKEW_LANES; i++) begin
        if (skew_history.size() < i) begin
            if (skew_out_valid[i] !== 1'b0)
                tb_error($sformatf("%s lane %0d: valid=%b, expected 0 (%0d beats since reset)",
                                   when_text, i, skew_out_valid[i], skew_history.size()));
        end
        else begin
            if (skew_out_valid[i] !== skew_history[i-1].valid[i])
                tb_error($sformatf("%s lane %0d: valid=%b expected %b", when_text, i,
                                   skew_out_valid[i], skew_history[i-1].valid[i]));
            // Data travels even when the beat is invalid.
            if (skew_out_data[i] !== skew_history[i-1].data[i])
                tb_error($sformatf("%s lane %0d: data=%h expected %h", when_text, i,
                                   skew_out_data[i], skew_history[i-1].data[i]));
        end
    end
endtask

function automatic logic [SKEW_WIDTH-1:0] skew_random_word();
    logic [SKEW_WIDTH-1:0] word;
    for (int b = 0; b < SKEW_WIDTH; b++) word[b] = $urandom_range(0, 1);
    return word;
endfunction

// Data of the next beat. pattern = 1: lane i of beat n carries n*LANES+i
// (readable in waveforms); pattern = 0: random.
task automatic skew_drive(input logic [SKEW_LANES-1:0] valid, input bit pattern);
    for (int i = 0; i < SKEW_LANES; i++)
        skew_in_data[i] = pattern ? SKEW_WIDTH'(skew_beat_count * SKEW_LANES + i)
                                  : skew_random_word();
    skew_in_valid = valid;
    skew_beat_count++;
endtask

// One clock cycle: drive a beat, apply step / reset at the rising edge, check.
task automatic skew_cycle(input bit step, input logic [SKEW_LANES-1:0] valid,
                          input bit pattern = 0, input bit reset_n = 1);
    skew_beat_t beat;
    string      when_text;
    @(negedge clk);
    skew_rst_n   = reset_n;
    skew_step_en = step;
    skew_drive(valid, pattern);
    #1;
    skew_check_lane0("before edge");
    @(posedge clk);
    if (!reset_n) begin
        skew_history.delete();
    end
    else if (step) begin
        beat.data  = skew_in_data;
        beat.valid = skew_in_valid;
        skew_history.push_front(beat);
        if (skew_history.size() > SKEW_LANES) void'(skew_history.pop_back());
    end
    #1;
    when_text = reset_n ? (step ? "step" : "stall") : "reset";   // xsim 2025.1 crashes on a
    skew_check_outputs(when_text);                 // string ternary passed to a string argument
endtask

// Every skew test starts from reset (with step_en = 1, as in SK1).
task automatic skew_reset();
    skew_beat_count = 0;
    skew_cycle(1, '1, 1, 0);
endtask

function automatic logic [SKEW_LANES-1:0] skew_random_valid();
    logic [SKEW_LANES-1:0] valid;
    for (int i = 0; i < SKEW_LANES; i++) valid[i] = $urandom_range(0, 1);
    return valid;
endfunction
