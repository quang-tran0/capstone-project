// RS5: random in_valid and out_ready: no element is lost, duplicated or
// reordered, and the output holds while out_ready = 0.
task automatic rs_backpressure_test();
    rs_reset();
    repeat (500) rs_stim.push_back(rs_random_elem());
    rs_run(50, 50);
    repeat (300) rs_stim.push_back(rs_random_elem());
    rs_run(90, 20);
    repeat (300) rs_stim.push_back(rs_random_elem());
    rs_run(20, 90);
endtask
