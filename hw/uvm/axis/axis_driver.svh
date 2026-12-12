// AXI4-Stream drivers.
//   axis_master_driver: sends each packet from its sequencer, beat by beat,
//                       with the idle gaps of the item; TLAST on the last beat.
//   axis_slave_driver:  has no sequencer; drives TREADY every cycle according
//                       to cfg.ready_pct.

class axis_master_driver #(int DATA_W = 128) extends uvm_driver #(axis_item #(DATA_W));
    `uvm_component_param_utils(axis_master_driver #(DATA_W))

    axis_config #(DATA_W)     cfg;
    virtual axis_if #(DATA_W) vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(axis_config #(DATA_W))::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "axis_config not set for the master driver")
        vif = cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
        vif.tvalid <= 1'b0;
        vif.tlast  <= 1'b0;
        vif.tdata  <= '0;
        @(vif.mst_cb iff vif.rst_n);
        forever begin
            seq_item_port.get_next_item(req);
            foreach (req.data[i]) send_beat(req.data[i], i == req.data.size() - 1, req.gap[i]);
            `uvm_info("AXIS_DRV", {"sent ", req.convert2string()}, UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask

    protected task send_beat(bit [DATA_W-1:0] data, bit last, int unsigned gap);
        int unsigned n = 0;
        if (gap > 0) begin
            vif.mst_cb.tvalid <= 1'b0;
            if (cfg.idle_x) begin
                vif.mst_cb.tdata <= 'x;
                vif.mst_cb.tlast <= 1'bx;
            end
            repeat (gap) @(vif.mst_cb);
        end
        vif.mst_cb.tdata  <= data;
        vif.mst_cb.tlast  <= last;
        vif.mst_cb.tvalid <= 1'b1;
        do begin
            @(vif.mst_cb);
            if (cfg.timeout_cycles != 0 && n++ >= cfg.timeout_cycles)
                `uvm_fatal("AXIS_HANG", $sformatf("TREADY did not arrive within %0d cycles",
                                                  cfg.timeout_cycles))
        end while (!vif.mst_cb.tready);
        // Drop TVALID; the next beat raises it again in the same cycle if it has no gap.
        vif.mst_cb.tvalid <= 1'b0;
        if (cfg.idle_x) begin
            vif.mst_cb.tdata <= 'x;
            vif.mst_cb.tlast <= 1'bx;
        end
    endtask
endclass

class axis_slave_driver #(int DATA_W = 128) extends uvm_component;
    `uvm_component_param_utils(axis_slave_driver #(DATA_W))

    axis_config #(DATA_W)     cfg;
    virtual axis_if #(DATA_W) vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(axis_config #(DATA_W))::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "axis_config not set for the slave driver")
        vif = cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
        vif.tready <= 1'b0;
        @(vif.slv_cb iff vif.rst_n);
        forever begin
            // ready_pct is read every cycle, so a test may change it while running.
            vif.slv_cb.tready <= ($urandom_range(99) < cfg.ready_pct);
            @(vif.slv_cb);
        end
    endtask
endclass
