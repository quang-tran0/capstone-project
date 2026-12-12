`timescale 1ns/1ps

// AXI4-Stream UVM agent (master or slave, parameterized by TDATA width).
// Protocol only: it knows nothing about what the beats mean. Compile
// axis_if.sv next to it.
package axis_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "axis_item.svh"
    `include "axis_config.svh"
    `include "axis_driver.svh"
    `include "axis_monitor.svh"
    `include "axis_agent.svh"
    `include "axis_seq_lib.svh"
endpackage
