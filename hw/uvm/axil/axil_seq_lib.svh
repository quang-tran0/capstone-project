// AXI4-Lite sequences.
//
// axil_base_seq gives write() and read() tasks; register-level sequences of a
// DUT (e.g. "program the dimensions, then start") extend it and only call
// those, so they never touch the bus timing.

class axil_base_seq extends uvm_sequence #(axil_item);
    `uvm_object_utils(axil_base_seq)

    function new(string name = "axil_base_seq");
        super.new(name);
    endfunction

    // Writes data to addr and returns the response.
    task write(input bit [31:0] addr, input bit [31:0] data, output axil_resp_e resp,
               input bit [3:0] strb = 4'hF);
        axil_item t = axil_item::type_id::create("t");
        start_item(t);
        if (!t.randomize() with { kind == AXIL_WRITE; addr == local::addr;
                                  data == local::data; strb == local::strb; })
            `uvm_fatal("RAND", "axil_item randomization failed")
        finish_item(t);
        resp = t.resp;
    endtask

    // Reads addr and returns the data and the response.
    task read(input bit [31:0] addr, output bit [31:0] data, output axil_resp_e resp);
        axil_item t = axil_item::type_id::create("t");
        start_item(t);
        if (!t.randomize() with { kind == AXIL_READ; addr == local::addr; })
            `uvm_fatal("RAND", "axil_item randomization failed")
        finish_item(t);
        data = t.data;
        resp = t.resp;
    endtask
endclass

// One write. Set addr, data (and strb) before start().
class axil_write_seq extends axil_base_seq;
    `uvm_object_utils(axil_write_seq)

    bit [31:0]  addr;
    bit [31:0]  data;
    bit [3:0]   strb = 4'hF;
    axil_resp_e resp;

    function new(string name = "axil_write_seq");
        super.new(name);
    endfunction

    task body();
        write(addr, data, resp, strb);
    endtask
endclass

// One read. Set addr before start(); data and resp hold the result after it.
class axil_read_seq extends axil_base_seq;
    `uvm_object_utils(axil_read_seq)

    bit [31:0]  addr;
    bit [31:0]  data;
    axil_resp_e resp;

    function new(string name = "axil_read_seq");
        super.new(name);
    endfunction

    task body();
        read(addr, data, resp);
    endtask
endclass

// num_items random reads and writes, word-aligned, in [addr_lo, addr_hi].
class axil_random_seq extends axil_base_seq;
    `uvm_object_utils(axil_random_seq)

    int unsigned num_items = 50;
    bit [31:0]   addr_lo   = 32'h0;
    bit [31:0]   addr_hi   = 32'hFFC;
    bit          rand_strb = 1'b1;   // 0: always full-word writes

    function new(string name = "axil_random_seq");
        super.new(name);
    endfunction

    task body();
        repeat (num_items) begin
            axil_item t = axil_item::type_id::create("t");
            start_item(t);
            if (!t.randomize() with { addr inside {[addr_lo:addr_hi]};
                                      !rand_strb -> strb == 4'hF; })
                `uvm_fatal("RAND", "axil_item randomization failed")
            finish_item(t);
        end
    endtask
endclass
