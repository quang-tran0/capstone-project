// AXI4-Stream monitor. Collects the accepted beats and sends one packet on ap
// at each beat with TLAST.

class axis_monitor #(int DATA_W = 128) extends uvm_monitor;
    `uvm_component_param_utils(axis_monitor #(DATA_W))

    uvm_analysis_port #(axis_item #(DATA_W)) ap;

    axis_config #(DATA_W)     cfg;
    virtual axis_if #(DATA_W) vif;

    int unsigned num_beats, num_packets;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(axis_config #(DATA_W))::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "axis_config not set for the monitor")
        vif = cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
        bit [DATA_W-1:0] beats[$];
        forever begin
            @(vif.mon_cb);
            if (!vif.rst_n) begin
                beats.delete();
                continue;
            end
            if (vif.mon_cb.tvalid && vif.mon_cb.tready) begin
                beats.push_back(vif.mon_cb.tdata);
                num_beats++;
                if (vif.mon_cb.tlast) begin
                    axis_item #(DATA_W) t = axis_item #(DATA_W)::type_id::create("t");
                    t.data = new[beats.size()];
                    t.gap  = new[beats.size()];
                    foreach (beats[i]) t.data[i] = beats[i];
                    beats.delete();
                    num_packets++;
                    `uvm_info("AXIS_MON", t.convert2string(), UVM_HIGH)
                    ap.write(t);
                end
            end
        end
    endtask

    function void report_phase(uvm_phase phase);
        `uvm_info("AXIS_MON", $sformatf("%0d packets, %0d beats", num_packets, num_beats),
                  UVM_MEDIUM)
    endfunction
endclass
