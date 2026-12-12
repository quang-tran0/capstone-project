// UVM agent self-test, in compile order. Paths relative to hw/.
// Include directories (for the `included .svh files) are listed in hw/sim/Makefile.

// DUT used by the self-test (official RTL)
rtl/common/sync_fifo.sv

// Protocol checkers, instantiated next to the interfaces in tb_agent_selftest
sva/axil_protocol_sva.sv
sva/axis_protocol_sva.sv

// Agents
uvm/axil/axil_if.sv
uvm/axil/axil_pkg.sv
uvm/axis/axis_if.sv
uvm/axis/axis_pkg.sv

// Self-test bench
uvm/selftest/axil_ram_slave.sv
uvm/selftest/agent_selftest_pkg.sv
uvm/selftest/tb_agent_selftest.sv
