// AXI4-Stream sequences (master side).

// num_packets random packets of min_beats..max_beats beats, with idle gaps of
// 0..max_gap cycles before each beat (max_gap = 0: back-to-back beats).
class axis_random_seq #(int DATA_W = 128) extends uvm_sequence #(axis_item #(DATA_W));
    `uvm_object_param_utils(axis_random_seq #(DATA_W))

    int unsigned num_packets = 10;
    int unsigned min_beats   = 1;
    int unsigned max_beats   = 16;
    int unsigned max_gap     = 2;

    function new(string name = "axis_random_seq");
        super.new(name);
    endfunction

    task body();
        repeat (num_packets) begin
            axis_item #(DATA_W) t = axis_item #(DATA_W)::type_id::create("t");
            start_item(t);
            if (!t.randomize() with { data.size() >= min_beats; data.size() <= max_beats;
                                      foreach (gap[i]) gap[i] <= max_gap; })
                `uvm_fatal("RAND", "axis_item randomization failed")
            finish_item(t);
        end
    endtask
endclass

// Sends the beats given in data as one packet (for directed tests and, later,
// for operand streams read from golden-model vector files).
class axis_packet_seq #(int DATA_W = 128) extends uvm_sequence #(axis_item #(DATA_W));
    `uvm_object_param_utils(axis_packet_seq #(DATA_W))

    bit [DATA_W-1:0] data[];
    int unsigned     gap = 0;    // idle cycles before every beat

    function new(string name = "axis_packet_seq");
        super.new(name);
    endfunction

    task body();
        axis_item #(DATA_W) t = axis_item #(DATA_W)::type_id::create("t");
        if (data.size() == 0) `uvm_fatal("EMPTY", "axis_packet_seq.data is empty")
        start_item(t);
        t.data = data;
        t.gap  = new[data.size()];
        foreach (t.gap[i]) t.gap[i] = gap;
        finish_item(t);
    endtask
endclass
