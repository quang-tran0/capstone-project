// AXI4-Stream agent. cfg.role chooses the side it plays when active:
//   AXIS_MASTER: sequencer + master driver (sends packets)
//   AXIS_SLAVE:  slave driver (TREADY only, no sequencer)
// The monitor is always present; packets seen on the bus come out of ap.

class axis_agent #(int DATA_W = 128) extends uvm_agent;
    `uvm_component_param_utils(axis_agent #(DATA_W))

    typedef uvm_sequencer #(axis_item #(DATA_W)) sequencer_t;

    axis_config #(DATA_W)        cfg;
    sequencer_t                  sqr;
    axis_master_driver #(DATA_W) mdrv;
    axis_slave_driver #(DATA_W)  sdrv;
    axis_monitor #(DATA_W)       mon;

    uvm_analysis_port #(axis_item #(DATA_W)) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(axis_config #(DATA_W))::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "axis_config not set for the agent")
        if (cfg.vif == null)
            `uvm_fatal("NOVIF", "axis_config.vif is null")
        uvm_config_db#(axis_config #(DATA_W))::set(this, "*", "cfg", cfg);

        mon = axis_monitor #(DATA_W)::type_id::create("mon", this);
        if (cfg.is_active == UVM_ACTIVE) begin
            if (cfg.role == AXIS_MASTER) begin
                sqr  = sequencer_t::type_id::create("sqr", this);
                mdrv = axis_master_driver #(DATA_W)::type_id::create("mdrv", this);
            end else begin
                sdrv = axis_slave_driver #(DATA_W)::type_id::create("sdrv", this);
            end
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        ap = mon.ap;
        if (cfg.is_active == UVM_ACTIVE && cfg.role == AXIS_MASTER)
            mdrv.seq_item_port.connect(sqr.seq_item_export);
    endfunction
endclass
