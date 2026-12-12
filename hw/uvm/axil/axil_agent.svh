// AXI4-Lite master agent: sequencer + driver when active, monitor always.
// Transfers seen on the bus come out of ap.

typedef uvm_sequencer #(axil_item) axil_sequencer;

class axil_agent extends uvm_agent;
    `uvm_component_utils(axil_agent)

    axil_config    cfg;
    axil_sequencer sqr;
    axil_driver    drv;
    axil_monitor   mon;

    uvm_analysis_port #(axil_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(axil_config)::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "axil_config not set for the agent")
        if (cfg.vif == null)
            `uvm_fatal("NOVIF", "axil_config.vif is null")
        uvm_config_db#(axil_config)::set(this, "*", "cfg", cfg);

        mon = axil_monitor::type_id::create("mon", this);
        if (cfg.is_active == UVM_ACTIVE) begin
            sqr = axil_sequencer::type_id::create("sqr", this);
            drv = axil_driver::type_id::create("drv", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        ap = mon.ap;
        if (cfg.is_active == UVM_ACTIVE)
            drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction
endclass
