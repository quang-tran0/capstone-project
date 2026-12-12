`timescale 1ns/1ps

// AXI4-Lite UVM agent (master). Protocol only: it knows nothing about the
// register map of a DUT. Compile axil_if.sv next to it.
package axil_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    `include "axil_item.svh"
    `include "axil_config.svh"
    `include "axil_driver.svh"
    `include "axil_monitor.svh"
    `include "axil_agent.svh"
    `include "axil_seq_lib.svh"
endpackage
