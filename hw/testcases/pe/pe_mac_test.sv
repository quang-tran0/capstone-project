// R2: directed MACs; R3: no MAC without a_valid, b_valid or step_en.
//                    rst en clr    a    b  av bv
task automatic pe_mac_test();
    pe_reset();
    pe_step(0, 1, 0,    2,   3, 1, 1);   // 6
    pe_step(0, 1, 0,   -4,   5, 1, 1);   // 6 - 20 = -14
    pe_step(0, 1, 0,    9,   9, 0, 1);   // a not valid
    pe_step(0, 1, 0,    9,   9, 1, 0);   // b not valid
    pe_step(0, 1, 0,    9,   9, 0, 0);   // neither valid
    pe_step(0, 0, 0,    9,   9, 1, 1);   // step_en low
    pe_step(0, 1, 0,    7,  -3, 1, 1);   // -14 - 21 = -35
endtask
