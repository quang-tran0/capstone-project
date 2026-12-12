// Configuration of one AXI4-Lite agent. The test creates it, sets vif and
// puts it in the config DB under "cfg" for the agent.

class axil_config extends uvm_object;
    virtual axil_if         vif;
    uvm_active_passive_enum is_active = UVM_ACTIVE;

    // A channel that waits longer than this for its READY / VALID is a hang:
    // the driver stops the test with UVM_FATAL. 0 waits forever.
    int unsigned timeout_cycles = 10000;

    `uvm_object_utils_begin(axil_config)
        `uvm_field_enum(uvm_active_passive_enum, is_active, UVM_ALL_ON)
        `uvm_field_int(timeout_cycles, UVM_ALL_ON | UVM_DEC)
    `uvm_object_utils_end

    function new(string name = "axil_config");
        super.new(name);
    endfunction
endclass
