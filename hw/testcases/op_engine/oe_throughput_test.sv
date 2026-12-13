// OE5, RB4, GE3, QU5, SM6, LN6: with tvalid and m_tready always 1, the cycles of a job stay
// within the bounds of the spec (printed per row for the implementation results).
task automatic oe_throughput_test();
    struct { logic [2:0] op; int len, rows, bound; } cases [6];
    cases = '{
        '{OE_GELU,    384, 16, 96 * 16 + 30},             // one beat per cycle
        '{OE_QUANT,  1536,  4, 384 * 5 + 16 * 4 + 40},    // first row loaded, then one row per 384 + few
        '{OE_QUANT,    32, 64, 16 * 64 + 40},             // short rows: two banks, (8+4+10+9)/2
        '{OE_SOFTMAX, 128, 32, 36 * 32 + 40},             // 32 beats + 4 per row
        '{OE_SOFTMAX,  32, 64, 12 * 64 + 40},
        '{OE_LN,      384,  8, 96 * 2 + (96 * 2 + 50) * 8 + 40}  // two passes + 50 per row
    };
    oe_reset();
    foreach (cases[i]) begin
        oe_random_job(cases[i].op, cases[i].len, cases[i].rows);
        oe_run(cases[i].op, cases[i].len, cases[i].rows, 100, 100);
        $display("  %s len %0d: %0d rows in %0d cycles, %0.1f cycles per row (%0d input beats per row)",
                 oe_op_name(cases[i].op), cases[i].len, cases[i].rows, oe_cycles,
                 real'(oe_cycles) / cases[i].rows, (cases[i].len + 3) / 4);
        if (oe_cycles > cases[i].bound)
            tb_error($sformatf("%s len %0d: %0d cycles, bound %0d", oe_op_name(cases[i].op),
                               cases[i].len, oe_cycles, cases[i].bound));
    end
endtask
