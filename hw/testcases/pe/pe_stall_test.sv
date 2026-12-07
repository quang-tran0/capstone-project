// R4, R5: during a stall (step_en = 0) the inputs keep changing; acc, data and
// valid outputs must all hold.
task automatic pe_stall_test();
    pe_reset();
    pe_step(0, 1, 0, 11, -5, 1, 1);
    repeat (5) pe_step(0, 0, 0, pe_pick(), pe_pick(), 1, 1);
    repeat (5) pe_step(0, 0, 0, pe_pick(), pe_pick(),
                       $urandom_range(0, 1), $urandom_range(0, 1));
    pe_step(0, 1, 0, 2, 2, 1, 1);        // resumes after the stall
    pe_step(0, 1, 0, 0, 0, 0, 0);        // invalid step clears the forwarded valids
    repeat (3) pe_step(0, 0, 0, pe_pick(), pe_pick(), 1, 1);
endtask
