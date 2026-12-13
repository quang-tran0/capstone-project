// Test factory, included inside module testbench (hw/tb/testbench.sv).
//
// Every test is a task in hw/testcases/<block>/<name>.sv and is selected at
// run time with +TESTNAME=<name>. All files share the testbench scope, so
// every helper and variable carries its block prefix (pe_, fifo_, sa_, skew_, drain_, rs_, gt_, ab_, bt_, ld_, op_, gc_, ax_, oe_, top_).
//
// Adding a test:
//   1. write hw/testcases/<block>/<name>.sv containing  task automatic <name>();
//   2. `include it below
//   3. add it to tb_run_test() and tb_list_tests()
//   4. add a line to hw/sim/regress.list

// ---- pe ----
`include "pe/pe_common.sv"
`include "pe/pe_reset_test.sv"
`include "pe/pe_mac_test.sv"
`include "pe/pe_stall_test.sv"
`include "pe/pe_clear_test.sv"
`include "pe/pe_extreme_test.sv"
`include "pe/pe_overflow_test.sv"
`include "pe/pe_random_test.sv"

// ---- sync_fifo ----
`include "sync_fifo/fifo_common.sv"
`include "sync_fifo/fifo_reset_test.sv"
`include "sync_fifo/fifo_empty_test.sv"
`include "sync_fifo/fifo_full_test.sv"
`include "sync_fifo/fifo_random_test.sv"

// ---- systolic_array ----
`include "systolic_array/sa_common.sv"
`include "systolic_array/sa_zero_test.sv"
`include "systolic_array/sa_identity_test.sv"
`include "systolic_array/sa_extreme_test.sv"
`include "systolic_array/sa_random_gemm_test.sv"
`include "systolic_array/sa_bubble_test.sv"
`include "systolic_array/sa_max_k_test.sv"
`include "systolic_array/sa_partial_tile_test.sv"
`include "systolic_array/sa_clear_test.sv"
`include "systolic_array/sa_reset_test.sv"

// ---- skew_buffer ----
`include "skew_buffer/skew_common.sv"
`include "skew_buffer/skew_reset_test.sv"
`include "skew_buffer/skew_delay_test.sv"
`include "skew_buffer/skew_stall_test.sv"
`include "skew_buffer/skew_valid_test.sv"
`include "skew_buffer/skew_random_test.sv"

// ---- array_drain ----
`include "array_drain/drain_common.sv"
`include "array_drain/drain_reset_test.sv"
`include "array_drain/drain_order_test.sv"
`include "array_drain/drain_backpressure_test.sv"
`include "array_drain/drain_hold_test.sv"
`include "array_drain/drain_start_busy_test.sv"
`include "array_drain/drain_random_test.sv"

// ---- rescale_unit ----
`include "rescale_unit/rs_common.sv"
`include "rescale_unit/rs_reset_test.sv"
`include "rescale_unit/rs_corner_test.sv"
`include "rescale_unit/rs_throughput_test.sv"
`include "rescale_unit/rs_backpressure_test.sv"
`include "rescale_unit/rs_random_test.sv"
`include "rescale_unit/rs_vector_test.sv"

// ---- gemm_tile ----
`include "gemm_tile/gt_common.sv"
`include "gemm_tile/gt_reset_test.sv"
`include "gemm_tile/gt_identity_test.sv"
`include "gemm_tile/gt_timing_test.sv"
`include "gemm_tile/gt_random_test.sv"
`include "gemm_tile/gt_backpressure_test.sv"
`include "gemm_tile/gt_kmax_test.sv"
`include "gemm_tile/gt_vector_test.sv"

// ---- a_buffer, b_tile_buffer ----
`include "a_buffer/ab_common.sv"
`include "a_buffer/ab_reset_test.sv"
`include "a_buffer/ab_fill_test.sv"
`include "a_buffer/ab_backpressure_test.sv"
`include "a_buffer/ab_random_test.sv"
`include "b_tile_buffer/bt_common.sv"
`include "b_tile_buffer/bt_reset_test.sv"
`include "b_tile_buffer/bt_pingpong_test.sv"
`include "b_tile_buffer/bt_flags_test.sv"
`include "b_tile_buffer/bt_random_test.sv"

// ---- gemm_loader ----
`include "gemm_loader/ld_common.sv"
`include "gemm_loader/ld_basic_test.sv"
`include "gemm_loader/ld_batch_test.sv"
`include "gemm_loader/ld_backpressure_test.sv"
`include "gemm_loader/ld_proto_test.sv"
`include "gemm_loader/ld_random_test.sv"

// ---- out_packer ----
`include "out_packer/op_common.sv"
`include "out_packer/op_reset_test.sv"
`include "out_packer/op_basic_test.sv"
`include "out_packer/op_throughput_test.sv"
`include "out_packer/op_backpressure_test.sv"
`include "out_packer/op_random_test.sv"

// ---- axil_regs ----
`include "axil_regs/ax_common.sv"
`include "axil_regs/ax_reset_test.sv"
`include "axil_regs/ax_rw_test.sv"
`include "axil_regs/ax_ctrl_test.sv"
`include "axil_regs/ax_status_test.sv"
`include "axil_regs/ax_handshake_test.sv"

// ---- gemm_ctrl (in a harness of the real blocks) ----
`include "gemm_ctrl/gc_common.sv"
`include "gemm_ctrl/gc_reset_test.sv"
`include "gemm_ctrl/gc_basic_test.sv"
`include "gemm_ctrl/gc_batch_test.sv"
`include "gemm_ctrl/gc_backpressure_test.sv"
`include "gemm_ctrl/gc_timing_test.sv"
`include "gemm_ctrl/gc_kmax_test.sv"
`include "gemm_ctrl/gc_random_test.sv"
// ---- op_engine (stretch operators) ----
`include "op_engine/oe_common.sv"
`include "op_engine/oe_reset_test.sv"
`include "op_engine/oe_vector_test.sv"
`include "op_engine/oe_random_test.sv"
`include "op_engine/oe_backpressure_test.sv"
`include "op_engine/oe_throughput_test.sv"
`include "op_engine/oe_proto_test.sv"
`include "op_engine/oe_overflow_test.sv"

// ---- tpu_top ----
`include "tpu_top/top_common.sv"
`include "tpu_top/top_reset_test.sv"
`include "tpu_top/top_job_test.sv"
`include "tpu_top/top_vector_test.sv"
`include "tpu_top/top_proto_test.sv"
`include "tpu_top/top_soft_reset_test.sv"
`include "tpu_top/top_ops_test.sv"

task automatic tb_run_test(input string name);
    case (name)
        "pe_reset_test":        pe_reset_test();
        "pe_mac_test":          pe_mac_test();
        "pe_stall_test":        pe_stall_test();
        "pe_clear_test":        pe_clear_test();
        "pe_extreme_test":      pe_extreme_test();
        "pe_overflow_test":     pe_overflow_test();
        "pe_random_test":       pe_random_test();

        "fifo_reset_test":      fifo_reset_test();
        "fifo_empty_test":      fifo_empty_test();
        "fifo_full_test":       fifo_full_test();
        "fifo_random_test":     fifo_random_test();

        "sa_zero_test":         sa_zero_test();
        "sa_identity_test":     sa_identity_test();
        "sa_extreme_test":      sa_extreme_test();
        "sa_random_gemm_test":  sa_random_gemm_test();
        "sa_bubble_test":       sa_bubble_test();
        "sa_max_k_test":        sa_max_k_test();
        "sa_partial_tile_test": sa_partial_tile_test();
        "sa_clear_test":        sa_clear_test();
        "sa_reset_test":        sa_reset_test();

        "skew_reset_test":      skew_reset_test();
        "skew_delay_test":      skew_delay_test();
        "skew_stall_test":      skew_stall_test();
        "skew_valid_test":      skew_valid_test();
        "skew_random_test":     skew_random_test();

        "drain_reset_test":        drain_reset_test();
        "drain_order_test":        drain_order_test();
        "drain_backpressure_test": drain_backpressure_test();
        "drain_hold_test":         drain_hold_test();
        "drain_start_busy_test":   drain_start_busy_test();
        "drain_random_test":       drain_random_test();

        "rs_reset_test":           rs_reset_test();
        "rs_corner_test":          rs_corner_test();
        "rs_throughput_test":      rs_throughput_test();
        "rs_backpressure_test":    rs_backpressure_test();
        "rs_random_test":          rs_random_test();
        "rs_vector_test":          rs_vector_test();

        "gt_reset_test":           gt_reset_test();
        "gt_identity_test":        gt_identity_test();
        "gt_timing_test":          gt_timing_test();
        "gt_random_test":          gt_random_test();
        "gt_backpressure_test":    gt_backpressure_test();
        "gt_kmax_test":            gt_kmax_test();
        "gt_vector_test":          gt_vector_test();

        "ab_reset_test":           ab_reset_test();
        "ab_fill_test":            ab_fill_test();
        "ab_backpressure_test":    ab_backpressure_test();
        "ab_random_test":          ab_random_test();
        "bt_reset_test":           bt_reset_test();
        "bt_pingpong_test":        bt_pingpong_test();
        "bt_flags_test":           bt_flags_test();
        "bt_random_test":          bt_random_test();

        "ld_basic_test":           ld_basic_test();
        "ld_batch_test":           ld_batch_test();
        "ld_backpressure_test":    ld_backpressure_test();
        "ld_proto_test":           ld_proto_test();
        "ld_random_test":          ld_random_test();

        "op_reset_test":           op_reset_test();
        "op_basic_test":           op_basic_test();
        "op_throughput_test":      op_throughput_test();
        "op_backpressure_test":    op_backpressure_test();
        "op_random_test":          op_random_test();

        "ax_reset_test":           ax_reset_test();
        "ax_rw_test":              ax_rw_test();
        "ax_ctrl_test":            ax_ctrl_test();
        "ax_status_test":          ax_status_test();
        "ax_handshake_test":       ax_handshake_test();

        "gc_reset_test":           gc_reset_test();
        "gc_basic_test":           gc_basic_test();
        "gc_batch_test":           gc_batch_test();
        "gc_backpressure_test":    gc_backpressure_test();
        "gc_timing_test":          gc_timing_test();
        "gc_kmax_test":            gc_kmax_test();
        "gc_random_test":          gc_random_test();

        "oe_reset_test":           oe_reset_test();
        "oe_vector_test":          oe_vector_test();
        "oe_random_test":          oe_random_test();
        "oe_backpressure_test":    oe_backpressure_test();
        "oe_throughput_test":      oe_throughput_test();
        "oe_proto_test":           oe_proto_test();
        "oe_overflow_test":        oe_overflow_test();

        "top_reset_test":          top_reset_test();
        "top_job_test":            top_job_test();
        "top_vector_test":         top_vector_test();
        "top_proto_test":          top_proto_test();
        "top_soft_reset_test":     top_soft_reset_test();
        "top_ops_test":            top_ops_test();

        default: begin
            tb_error($sformatf("unknown test '%s'", name));
            tb_list_tests();
        end
    endcase
endtask

task automatic tb_list_tests();
    $display("Available tests:");
    $display("  pe_reset_test pe_mac_test pe_stall_test pe_clear_test");
    $display("  pe_extreme_test pe_overflow_test pe_random_test");
    $display("  fifo_reset_test fifo_empty_test fifo_full_test fifo_random_test");
    $display("  sa_zero_test sa_identity_test sa_extreme_test sa_random_gemm_test");
    $display("  sa_bubble_test sa_max_k_test sa_partial_tile_test sa_clear_test sa_reset_test");
    $display("  skew_reset_test skew_delay_test skew_stall_test skew_valid_test skew_random_test");
    $display("  drain_reset_test drain_order_test drain_backpressure_test drain_hold_test");
    $display("  drain_start_busy_test drain_random_test");
    $display("  rs_reset_test rs_corner_test rs_throughput_test rs_backpressure_test");
    $display("  rs_random_test rs_vector_test");
    $display("  gt_reset_test gt_identity_test gt_timing_test gt_random_test");
    $display("  gt_backpressure_test gt_kmax_test gt_vector_test");
    $display("  ab_reset_test ab_fill_test ab_backpressure_test ab_random_test");
    $display("  bt_reset_test bt_pingpong_test bt_flags_test bt_random_test");
    $display("  ld_basic_test ld_batch_test ld_backpressure_test ld_proto_test ld_random_test");
    $display("  op_reset_test op_basic_test op_throughput_test op_backpressure_test op_random_test");
    $display("  ax_reset_test ax_rw_test ax_ctrl_test ax_status_test ax_handshake_test");
    $display("  gc_reset_test gc_basic_test gc_batch_test gc_backpressure_test gc_timing_test");
    $display("  gc_kmax_test gc_random_test");
    $display("  oe_reset_test oe_vector_test oe_random_test oe_backpressure_test");
    $display("  oe_throughput_test oe_proto_test oe_overflow_test");
    $display("  top_reset_test top_job_test top_vector_test top_proto_test top_soft_reset_test");
    $display("  top_ops_test");
endtask
