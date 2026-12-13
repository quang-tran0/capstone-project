// QU4, LN5, OE7: rows whose quantize peak is too large, or whose LayerNorm outputs do not
// fit 32 bits, give an overflow pulse; the other rows of the job are exact.
task automatic oe_overflow_test();
    longint x [], gamma [], beta [];
    oe_reset();
    // quantize: peak 2**31 in the second of three rows
    oe_clear_job();
    for (int r = 0; r < 3; r++) begin
        oe_random_row(x, 48, 20);
        if (r == 1) x[7] = -(longint'(1) <<< 31);
        oe_add_quant_row(x);
    end
    oe_stream[oe_stream.size() - 1].last = 1;
    oe_expect[oe_expect.size() - 1].last = 1;
    if (!oe_any_ovf) tb_error("test setup: quantize row does not overflow");
    oe_run(OE_QUANT, 48, 3, 70, 70);
    // LayerNorm: beta near the limit, gamma at its maximum
    gamma = new[16]; beta = new[16];
    foreach (gamma[i]) gamma[i] = 131071;
    foreach (beta[i])  beta[i]  = 64'sd2147483647 - 1000;
    oe_clear_job();
    oe_add_ln_params(gamma, beta);
    for (int r = 0; r < 3; r++) begin
        oe_random_row(x, 16, 20);
        if (r != 1) foreach (beta[i]) ; // other rows also overflow unless constant
        oe_add_ln_row(x, gamma, beta);
    end
    oe_stream[oe_stream.size() - 1].last = 1;
    oe_expect[oe_expect.size() - 1].last = 1;
    oe_run(OE_LN, 16, 3, 70, 70);
    // random jobs with overflowing rows allowed
    for (int j = 0; j < 6; j++) begin
        oe_random_job((j % 2) ? OE_LN : OE_QUANT, 24, 4, 1);
        oe_run((j % 2) ? OE_LN : OE_QUANT, 24, 4, 70, 70);
    end
endtask
