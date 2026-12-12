`timescale 1ns/1ps

// Self-test of the AXI4-Lite and AXI4-Stream agents, before any real DUT uses
// them (hw/uvm/selftest/tb_agent_selftest.sv):
//   AXI4-Lite:   axil_agent (master) -> axil_ram_slave; a scoreboard keeps a
//                copy of the RAM and checks every read and every response.
//   AXI4-Stream: axis_agent (master) -> sync_fifo (official RTL) -> axis_agent
//                (slave); a scoreboard checks that the packets come out
//                unchanged and in order.
// The protocol checkers of hw/sva/ watch all three buses.
package agent_selftest_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axil_pkg::*;
    import axis_pkg::*;

    localparam int AXIS_W    = 128;   // tpu_top stream width
    localparam int RAM_WORDS = 1024;  // must match axil_ram_slave in the testbench

    typedef axis_item #(AXIS_W)       axis_item_t;
    typedef axis_agent #(AXIS_W)      axis_agent_t;
    typedef axis_config #(AXIS_W)     axis_config_t;
    typedef axis_random_seq #(AXIS_W) axis_random_seq_t;

    `uvm_analysis_imp_decl(_in)
    `uvm_analysis_imp_decl(_out)

    // ---------------- AXI4-Lite scoreboard: reference RAM ----------------
    class axil_ram_scoreboard extends uvm_subscriber #(axil_item);
        `uvm_component_utils(axil_ram_scoreboard)

        bit [31:0]   model [RAM_WORDS];
        int unsigned num_writes, num_reads, num_errors_resp;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void write(axil_item t);
            bit in_range = t.addr[31:2] < RAM_WORDS;
            axil_resp_e exp_resp = in_range ? AXIL_OKAY : AXIL_SLVERR;

            if (t.resp != exp_resp)
                `uvm_error("AXIL_SB", $sformatf("%s: expected resp %s", t.convert2string(),
                                                exp_resp.name()))
            if (!in_range) num_errors_resp++;

            if (t.kind == AXIL_WRITE) begin
                num_writes++;
                if (in_range)
                    for (int b = 0; b < 4; b++)
                        if (t.strb[b]) model[t.addr[31:2]][8*b +: 8] = t.data[8*b +: 8];
            end else begin
                bit [31:0] exp_data = in_range ? model[t.addr[31:2]] : 32'hDEAD_BEEF;
                num_reads++;
                if (t.data !== exp_data)
                    `uvm_error("AXIL_SB", $sformatf("%s: expected data 0x%08h",
                                                    t.convert2string(), exp_data))
            end
        endfunction

        function void check_phase(uvm_phase phase);
            if (num_writes == 0 || num_reads == 0)
                `uvm_error("AXIL_SB", "the test made no write or no read")
        endfunction

        function void report_phase(uvm_phase phase);
            `uvm_info("AXIL_SB", $sformatf("%0d writes, %0d reads, %0d SLVERR",
                                           num_writes, num_reads, num_errors_resp), UVM_LOW)
        endfunction
    endclass

    // ---------------- AXI4-Stream scoreboard: in order, unchanged ----------------
    class axis_inorder_scoreboard extends uvm_component;
        `uvm_component_utils(axis_inorder_scoreboard)

        uvm_analysis_imp_in  #(axis_item_t, axis_inorder_scoreboard) in_imp;
        uvm_analysis_imp_out #(axis_item_t, axis_inorder_scoreboard) out_imp;

        protected axis_item_t expected[$];
        int unsigned          num_matched;

        function new(string name, uvm_component parent);
            super.new(name, parent);
            in_imp  = new("in_imp", this);
            out_imp = new("out_imp", this);
        endfunction

        function void write_in(axis_item_t t);
            expected.push_back(t);
        endfunction

        function void write_out(axis_item_t t);
            axis_item_t e;
            if (expected.size() == 0) begin
                `uvm_error("AXIS_SB", {"unexpected packet: ", t.convert2string()})
                return;
            end
            e = expected.pop_front();
            if (!t.compare(e))
                `uvm_error("AXIS_SB", {"packet mismatch\n  sent:     ", e.convert2string(),
                                       "\n  received: ", t.convert2string()})
            else num_matched++;
        endfunction

        function void check_phase(uvm_phase phase);
            if (expected.size() != 0)
                `uvm_error("AXIS_SB", $sformatf("%0d packets sent but never received",
                                                expected.size()))
            if (num_matched == 0)
                `uvm_error("AXIS_SB", "no packet went through")
        endfunction

        function void report_phase(uvm_phase phase);
            `uvm_info("AXIS_SB", $sformatf("%0d packets matched", num_matched), UVM_LOW)
        endfunction
    endclass

    // ---------------- Environment ----------------
    class agent_selftest_env extends uvm_env;
        `uvm_component_utils(agent_selftest_env)

        axil_agent              axil;
        axis_agent_t            axis_in, axis_out;
        axil_ram_scoreboard     axil_sb;
        axis_inorder_scoreboard axis_sb;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            axil     = axil_agent::type_id::create("axil", this);
            axis_in  = axis_agent_t::type_id::create("axis_in", this);
            axis_out = axis_agent_t::type_id::create("axis_out", this);
            axil_sb  = axil_ram_scoreboard::type_id::create("axil_sb", this);
            axis_sb  = axis_inorder_scoreboard::type_id::create("axis_sb", this);
        endfunction

        function void connect_phase(uvm_phase phase);
            axil.ap.connect(axil_sb.analysis_export);
            axis_in.ap.connect(axis_sb.in_imp);
            axis_out.ap.connect(axis_sb.out_imp);
        endfunction
    endclass

    // ---------------- Tests ----------------
    // Base test: builds the configs from the interfaces tb_top put in the config
    // DB, prints one TEST PASSED / TEST FAILED line like the common testbench.
    class agent_base_test extends uvm_test;
        `uvm_component_utils(agent_base_test)

        agent_selftest_env env;
        axil_config        axil_cfg;
        axis_config_t      in_cfg, out_cfg;

        // Knobs the derived tests change.
        int unsigned num_axil    = 100;
        int unsigned num_packets = 30;
        int unsigned max_gap     = 2;
        int unsigned ready_pct   = 70;

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            axil_cfg = axil_config::type_id::create("axil_cfg");
            in_cfg   = axis_config_t::type_id::create("in_cfg");
            out_cfg  = axis_config_t::type_id::create("out_cfg");
            if (!uvm_config_db#(virtual axil_if)::get(this, "", "axil_vif", axil_cfg.vif))
                `uvm_fatal("NOVIF", "axil_vif not in the config DB")
            if (!uvm_config_db#(virtual axis_if #(AXIS_W))::get(this, "", "axis_in_vif",
                                                               in_cfg.vif))
                `uvm_fatal("NOVIF", "axis_in_vif not in the config DB")
            if (!uvm_config_db#(virtual axis_if #(AXIS_W))::get(this, "", "axis_out_vif",
                                                               out_cfg.vif))
                `uvm_fatal("NOVIF", "axis_out_vif not in the config DB")
            in_cfg.role   = AXIS_MASTER;
            in_cfg.idle_x = 1'b1;
            out_cfg.role  = AXIS_SLAVE;
            configure();
            out_cfg.ready_pct = ready_pct;

            uvm_config_db#(axil_config)::set(this, "env.axil", "cfg", axil_cfg);
            uvm_config_db#(axis_config_t)::set(this, "env.axis_in", "cfg", in_cfg);
            uvm_config_db#(axis_config_t)::set(this, "env.axis_out", "cfg", out_cfg);
            env = agent_selftest_env::type_id::create("env", this);
        endfunction

        // Derived tests set the knobs here.
        virtual function void configure();
        endfunction

        task run_phase(uvm_phase phase);
            axil_random_seq   aseq = axil_random_seq::type_id::create("aseq");
            axis_random_seq_t sseq = axis_random_seq_t::type_id::create("sseq");
            phase.raise_objection(this);
            aseq.num_items   = num_axil;
            aseq.addr_lo     = 32'h0;
            aseq.addr_hi     = 4 * RAM_WORDS + 32'h40;   // a few addresses past the RAM
            sseq.num_packets = num_packets;
            sseq.max_gap     = max_gap;
            fork
                aseq.start(env.axil.sqr);
                sseq.start(env.axis_in.sqr);
            join
            // Let the last packets drain out of the FIFO.
            wait_axis_drained();
            phase.drop_objection(this);
        endtask

        protected task wait_axis_drained();
            int unsigned n = 0;
            while (env.axis_out.mon.num_packets < env.axis_in.mon.num_packets && n < 100000) begin
                @(posedge out_cfg.vif.clk);
                n++;
            end
        endtask

        function void report_phase(uvm_phase phase);
            uvm_report_server rs = uvm_report_server::get_server();
            int n_err = rs.get_severity_count(UVM_ERROR) + rs.get_severity_count(UVM_FATAL);
            if (n_err == 0) $display("TEST PASSED: %s", get_type_name());
            else            $display("TEST FAILED: %s, %0d errors", get_type_name(), n_err);
        endfunction
    endclass

    // A few transfers, no backpressure: the first thing to run when an agent changes.
    class agent_smoke_test extends agent_base_test;
        `uvm_component_utils(agent_smoke_test)
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        virtual function void configure();
            num_axil    = 20;
            num_packets = 5;
            max_gap     = 0;
            ready_pct   = 100;
        endfunction
    endclass

    // Random traffic on both buses with moderate backpressure (the defaults).
    class agent_random_test extends agent_base_test;
        `uvm_component_utils(agent_random_test)
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
    endclass

    // Heavy backpressure on the stream and back-to-back beats: the FIFO fills up.
    class agent_backpressure_test extends agent_base_test;
        `uvm_component_utils(agent_backpressure_test)
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        virtual function void configure();
            num_axil    = 20;
            num_packets = 40;
            max_gap     = 0;
            ready_pct   = 15;
        endfunction
    endclass
endpackage
