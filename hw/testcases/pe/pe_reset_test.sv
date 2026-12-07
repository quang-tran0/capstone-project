// R1, R7: reset clears acc and valids, and wins over clear and a valid MAC.
//                    rst en clr    a    b  av bv
task automatic pe_reset_test();
    pe_reset();
    pe_step(1, 1, 0,    5,   7, 1, 1);   // reset wins over a valid MAC
    pe_step(0, 1, 0,  100, 100, 1, 1);
    pe_step(0, 1, 0,  100, 100, 1, 1);
    pe_step(1, 1, 1,  100, 100, 1, 1);   // reset mid-tile, with clear and MAC
    pe_step(1, 0, 1,    0,   0, 0, 0);   // reset together with clear only
    pe_step(0, 1, 0,    3,   4, 1, 1);   // accumulates again after reset
    pe_step(0, 1, 0,   -2,   6, 1, 1);
endtask
