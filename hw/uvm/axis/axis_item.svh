// One AXI4-Stream packet: the beats from the first one to the one with TLAST.
// gap[i] is the number of idle cycles a master leaves before beat i; it is
// timing only and is ignored by compare().

class axis_item #(int DATA_W = 128) extends uvm_sequence_item;
    `uvm_object_param_utils(axis_item #(DATA_W))

    rand bit [DATA_W-1:0] data[];
    rand int unsigned     gap[];

    // Written with >= / <= because xsim does not support size() inside {...}.
    constraint c_len  { soft data.size() >= 1; soft data.size() <= 16;
                        gap.size() == data.size(); }
    constraint c_gaps { foreach (gap[i]) soft gap[i] inside {[0:2]}; }
    constraint c_order { solve data before gap; }

    function new(string name = "axis_item");
        super.new(name);
    endfunction

    virtual function void do_copy(uvm_object rhs);
        axis_item #(DATA_W) r;
        super.do_copy(rhs);
        if (!$cast(r, rhs)) `uvm_fatal("CAST", "do_copy: wrong type")
        data = r.data;
        gap  = r.gap;
    endfunction

    virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
        axis_item #(DATA_W) r;
        if (!$cast(r, rhs)) return 0;
        if (data.size() != r.data.size()) return 0;
        foreach (data[i]) if (data[i] !== r.data[i]) return 0;
        return super.do_compare(rhs, comparer);
    endfunction

    virtual function string convert2string();
        string s = $sformatf("%0d beats", data.size());
        foreach (data[i]) begin
            if (i == 4) begin
                s = {s, " ..."};
                break;
            end
            s = {s, $sformatf(" %0h", data[i])};
        end
        return s;
    endfunction
endclass
