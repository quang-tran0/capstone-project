// One AXI4-Lite transfer: a write (AW + W, then B) or a read (AR, then R).
// The driver fills in resp (and data, for a read) when the response arrives,
// so a sequence reads them from the same object after finish_item().

typedef enum bit {AXIL_READ = 1'b0, AXIL_WRITE = 1'b1} axil_kind_e;

typedef enum bit [1:0] {
    AXIL_OKAY   = 2'b00,
    AXIL_EXOKAY = 2'b01,   // not legal in AXI4-Lite, listed for decoding only
    AXIL_SLVERR = 2'b10,
    AXIL_DECERR = 2'b11
} axil_resp_e;

class axil_item extends uvm_sequence_item;
    rand axil_kind_e  kind;
    rand bit [31:0]   addr;
    rand bit [31:0]   data;       // write data, or the data a read returned
    rand bit [3:0]    strb;       // write strobes (ignored for reads)
    axil_resp_e       resp;

    // Master timing, in clock cycles. aw_delay / w_delay: before AWVALID / WVALID
    // (unequal values send the address and the data in either order); ar_delay:
    // before ARVALID; resp_delay: before BREADY / RREADY.
    rand int unsigned aw_delay, w_delay, ar_delay, resp_delay;

    constraint c_align  { addr[1:0] == 2'b00; }
    constraint c_strb   { soft strb == 4'hF; }
    constraint c_delays {
        soft aw_delay   inside {[0:3]};
        soft w_delay    inside {[0:3]};
        soft ar_delay   inside {[0:3]};
        soft resp_delay inside {[0:3]};
    }

    `uvm_object_utils_begin(axil_item)
        `uvm_field_enum(axil_kind_e, kind, UVM_ALL_ON)
        `uvm_field_int(addr, UVM_ALL_ON | UVM_HEX)
        `uvm_field_int(data, UVM_ALL_ON | UVM_HEX)
        `uvm_field_int(strb, UVM_ALL_ON | UVM_BIN)
        `uvm_field_enum(axil_resp_e, resp, UVM_ALL_ON)
        `uvm_field_int(aw_delay, UVM_ALL_ON | UVM_NOCOMPARE | UVM_DEC)
        `uvm_field_int(w_delay, UVM_ALL_ON | UVM_NOCOMPARE | UVM_DEC)
        `uvm_field_int(ar_delay, UVM_ALL_ON | UVM_NOCOMPARE | UVM_DEC)
        `uvm_field_int(resp_delay, UVM_ALL_ON | UVM_NOCOMPARE | UVM_DEC)
    `uvm_object_utils_end

    function new(string name = "axil_item");
        super.new(name);
    endfunction

    virtual function string convert2string();
        if (kind == AXIL_WRITE)
            return $sformatf("WRITE addr=0x%08h data=0x%08h strb=%04b resp=%s",
                             addr, data, strb, resp.name());
        return $sformatf("READ  addr=0x%08h data=0x%08h resp=%s", addr, data, resp.name());
    endfunction
endclass
