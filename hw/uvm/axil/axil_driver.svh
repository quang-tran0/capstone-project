// AXI4-Lite master driver. One transfer at a time: for a write, AW and W are
// offered independently (each after its own delay), then BREADY; for a read,
// AR, then RREADY. The response is written back into the item.

class axil_driver extends uvm_driver #(axil_item);
    `uvm_component_utils(axil_driver)

    axil_config     cfg;
    virtual axil_if vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(axil_config)::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "axil_config not set for the driver")
        vif = cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
        idle();
        @(vif.mst_cb iff vif.rst_n);
        forever begin
            seq_item_port.get_next_item(req);
            if (req.kind == AXIL_WRITE) begin
                fork
                    drive_aw(req);
                    drive_w(req);
                join
                wait_b(req);
            end else begin
                drive_ar(req);
                wait_r(req);
            end
            `uvm_info("AXIL_DRV", req.convert2string(), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask

    // All master outputs low (AXI: VALIDs low out of reset).
    protected task idle();
        vif.awvalid <= 1'b0;
        vif.wvalid  <= 1'b0;
        vif.arvalid <= 1'b0;
        vif.bready  <= 1'b0;
        vif.rready  <= 1'b0;
        vif.awaddr  <= '0;
        vif.wdata   <= '0;
        vif.wstrb   <= '0;
        vif.araddr  <= '0;
    endtask

    // Counts the cycles of one wait and stops the test if the bus hangs.
    protected function void check_timeout(int unsigned cycles, string what);
        if (cfg.timeout_cycles != 0 && cycles >= cfg.timeout_cycles)
            `uvm_fatal("AXIL_HANG", $sformatf("%s did not arrive within %0d cycles",
                                              what, cfg.timeout_cycles))
    endfunction

    protected task drive_aw(axil_item t);
        int unsigned n = 0;
        repeat (t.aw_delay) @(vif.mst_cb);
        vif.mst_cb.awaddr  <= t.addr;
        vif.mst_cb.awvalid <= 1'b1;
        do begin
            @(vif.mst_cb);
            check_timeout(n++, "AWREADY");
        end while (!vif.mst_cb.awready);
        vif.mst_cb.awvalid <= 1'b0;
    endtask

    protected task drive_w(axil_item t);
        int unsigned n = 0;
        repeat (t.w_delay) @(vif.mst_cb);
        vif.mst_cb.wdata  <= t.data;
        vif.mst_cb.wstrb  <= t.strb;
        vif.mst_cb.wvalid <= 1'b1;
        do begin
            @(vif.mst_cb);
            check_timeout(n++, "WREADY");
        end while (!vif.mst_cb.wready);
        vif.mst_cb.wvalid <= 1'b0;
    endtask

    protected task wait_b(axil_item t);
        int unsigned n = 0;
        repeat (t.resp_delay) @(vif.mst_cb);
        vif.mst_cb.bready <= 1'b1;
        do begin
            @(vif.mst_cb);
            check_timeout(n++, "BVALID");
        end while (!vif.mst_cb.bvalid);
        t.resp = axil_resp_e'(vif.mst_cb.bresp);
        vif.mst_cb.bready <= 1'b0;
    endtask

    protected task drive_ar(axil_item t);
        int unsigned n = 0;
        repeat (t.ar_delay) @(vif.mst_cb);
        vif.mst_cb.araddr  <= t.addr;
        vif.mst_cb.arvalid <= 1'b1;
        do begin
            @(vif.mst_cb);
            check_timeout(n++, "ARREADY");
        end while (!vif.mst_cb.arready);
        vif.mst_cb.arvalid <= 1'b0;
    endtask

    protected task wait_r(axil_item t);
        int unsigned n = 0;
        repeat (t.resp_delay) @(vif.mst_cb);
        vif.mst_cb.rready <= 1'b1;
        do begin
            @(vif.mst_cb);
            check_timeout(n++, "RVALID");
        end while (!vif.mst_cb.rvalid);
        t.data = vif.mst_cb.rdata;
        t.resp = axil_resp_e'(vif.mst_cb.rresp);
        vif.mst_cb.rready <= 1'b0;
    endtask
endclass
