// R6: acc_clear zeroes acc even during a stall, and wins over a MAC in the same
// cycle; forwarding is not affected by clear.
//                    rst en clr    a    b  av bv
task automatic pe_clear_test();
    pe_reset();
    pe_step(0, 1, 0,    5,   5, 1, 1);
    pe_step(0, 0, 1,    3,   3, 1, 1);   // clear during a stall
    pe_step(0, 1, 0,    3,   3, 1, 1);
    pe_step(0, 1, 1,    3,   3, 1, 1);   // clear in the same cycle as a valid MAC
    pe_step(0, 1, 0,   -6,   4, 1, 1);
    pe_step(0, 1, 1,    8,   8, 0, 1);   // clear with an invalid pair
    pe_step(0, 1, 1,    1,   1, 1, 1);   // two clears in a row
    pe_step(0, 1, 0,    1,   1, 1, 1);
endtask
