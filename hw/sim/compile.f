// Whole compile, in order: official RTL (paths relative to hw/rtl/), the protocol
// checkers (hw/sva/, top-level module sva_bind), then the testbench.
-F ../rtl/rtl.f
-F ../sva/sva.f
-f tb.f
