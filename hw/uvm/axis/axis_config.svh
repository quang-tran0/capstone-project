// Configuration of one AXI4-Stream agent. The test creates it, sets vif and
// the role, and puts it in the config DB under "cfg" for the agent.

typedef enum bit {AXIS_MASTER = 1'b0, AXIS_SLAVE = 1'b1} axis_role_e;

class axis_config #(int DATA_W = 128) extends uvm_object;
    `uvm_object_param_utils(axis_config #(DATA_W))

    virtual axis_if #(DATA_W) vif;
    uvm_active_passive_enum   is_active = UVM_ACTIVE;
    axis_role_e               role      = AXIS_MASTER;

    // Slave: chance, in percent, that TREADY is high in a given cycle
    // (100 = always ready, lower values create backpressure).
    int unsigned ready_pct = 100;

    // Master: drive TDATA/TLAST to X between beats, so a DUT that samples them
    // without TVALID shows X in its outputs. 0 holds the last beat instead.
    bit idle_x = 1'b0;

    // Master: a beat that waits longer than this for TREADY is a hang and stops
    // the test with UVM_FATAL. 0 waits forever.
    int unsigned timeout_cycles = 10000;

    function new(string name = "axis_config");
        super.new(name);
    endfunction
endclass
