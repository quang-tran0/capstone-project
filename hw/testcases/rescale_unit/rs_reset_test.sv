// RS1: reset empties the pipeline: out_valid = 0, and nothing in flight comes out.
task automatic rs_reset_test();
    rs_reset();
    repeat (20) rs_stim.push_back(rs_random_elem());
    repeat (RS_LATENCY + 3) rs_cycle(1, 0);   // fill the pipeline, output stalled
    rs_cycle(1, 1, 0);                        // reset
    repeat (RS_LATENCY + 2) rs_cycle(0, 1);   // nothing may come out
    rs_run();
endtask
