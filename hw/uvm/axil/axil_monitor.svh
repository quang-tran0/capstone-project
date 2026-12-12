// AXI4-Lite monitor. Rebuilds every completed transfer from the handshakes on
// the bus, independently of the driver, and sends it on ap when its response
// is accepted (B for a write, R for a read).

class axil_monitor extends uvm_monitor;
    `uvm_component_utils(axil_monitor)

    uvm_analysis_port #(axil_item) ap;

    axil_config     cfg;
    virtual axil_if vif;

    // Requests accepted but not yet answered (AXI4-Lite answers in order).
    protected bit [31:0] aw_q[$], ar_q[$];
    protected bit [35:0] w_q[$];          // {strb, data}

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(axil_config)::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "axil_config not set for the monitor")
        vif = cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
        forever begin
            @(vif.mon_cb);
            if (!vif.rst_n) begin
                aw_q.delete();
                w_q.delete();
                ar_q.delete();
                continue;
            end
            // Requests first: a response can never share the cycle of its own request.
            if (vif.mon_cb.awvalid && vif.mon_cb.awready) aw_q.push_back(vif.mon_cb.awaddr);
            if (vif.mon_cb.wvalid && vif.mon_cb.wready)
                w_q.push_back({vif.mon_cb.wstrb, vif.mon_cb.wdata});
            if (vif.mon_cb.arvalid && vif.mon_cb.arready) ar_q.push_back(vif.mon_cb.araddr);

            if (vif.mon_cb.bvalid && vif.mon_cb.bready) write_done();
            if (vif.mon_cb.rvalid && vif.mon_cb.rready) read_done();
        end
    endtask

    protected function void write_done();
        axil_item t;
        bit [35:0] w;
        if (aw_q.size() == 0 || w_q.size() == 0) begin
            `uvm_error("AXIL_MON", "B handshake without an accepted AW and W")
            return;
        end
        w = w_q.pop_front();
        t = axil_item::type_id::create("t");
        t.kind = AXIL_WRITE;
        t.addr = aw_q.pop_front();
        t.data = w[31:0];
        t.strb = w[35:32];
        t.resp = axil_resp_e'(vif.mon_cb.bresp);
        `uvm_info("AXIL_MON", t.convert2string(), UVM_HIGH)
        ap.write(t);
    endfunction

    protected function void read_done();
        axil_item t;
        if (ar_q.size() == 0) begin
            `uvm_error("AXIL_MON", "R handshake without an accepted AR")
            return;
        end
        t = axil_item::type_id::create("t");
        t.kind = AXIL_READ;
        t.addr = ar_q.pop_front();
        t.data = vif.mon_cb.rdata;
        t.resp = axil_resp_e'(vif.mon_cb.rresp);
        `uvm_info("AXIL_MON", t.convert2string(), UVM_HIGH)
        ap.write(t);
    endfunction
endclass
