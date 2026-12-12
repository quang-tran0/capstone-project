# -----------------------------------------------------------------------------
# Slang SystemVerilog configuration (also read by slang-based editor plugins).
# Paths after -F are relative to the file that lists them, so this works from
# any directory:  slang -f config/slang.f
# -----------------------------------------------------------------------------

--std 1800-2017
--timescale 1ns/1ps

-Wextra

# The common testbench and the protocol checkers bound to it (hw/sva/sva_bind.sv)
--top testbench
--top sva_bind

-F ../hw/rtl/rtl.f
-F ../hw/sva/sva.f
-F ../hw/sim/tb.f
