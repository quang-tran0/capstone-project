// RS1-RS6 together: random elements over all field ranges, random valid/ready,
// a reset every 997 elements. +NUM_ITEMS=<elements>, default 20000.
task automatic rs_random_test();
    int num_items = tb_plusarg_int("NUM_ITEMS", 20000);
    rs_reset();
    for (int done = 0; done < num_items; done += 997) begin
        repeat (997) rs_stim.push_back(rs_random_elem());
        rs_run(80, 80);
        rs_cycle(0, 1, 0);
    end
endtask
