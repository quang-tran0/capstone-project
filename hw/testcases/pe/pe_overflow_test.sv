// R9: the MiniLM bound K = 1536 does not overflow, and 2^17 products of 2^14
// wrap to -2^31 (the sum wraps at ACC_WIDTH bits).
task automatic pe_overflow_test();
    pe_reset();
    repeat (1536) pe_step(0, 1, 0, -128, -128, 1, 1);
    if (pe_acc_out !== 32'sd25165824)
        tb_error($sformatf("K = 1536 bound: acc_out = %0d", pe_acc_out));
    repeat (131072 - 1536) pe_step(0, 1, 0, -128, -128, 1, 1);
    if (pe_acc_out !== 32'sh80000000)
        tb_error($sformatf("wrap: acc_out = %0d", pe_acc_out));
endtask
