// RS4: with in_valid = 1 and out_ready = 1 the unit takes one element per cycle,
// the first result is valid LATENCY = 7 edges after it was accepted, and results
// come back to back.
task automatic rs_throughput_test();
    int first_out = -1, n = 64;
    rs_reset();
    repeat (n) rs_stim.push_back(rs_random_elem());
    for (int c = 0; c < n + RS_LATENCY + 2; c++) begin
        if (first_out < 0 && rs_out_valid) first_out = c;
        if (c > 0 && c <= n && !rs_in_ready) tb_error("in_ready low without back-pressure");
        rs_cycle(1, 1);
    end
    // check c runs after c edges; the first element is accepted at edge 1
    if (first_out != RS_LATENCY)
        tb_error($sformatf("first result at check %0d, expected %0d", first_out, RS_LATENCY));
    if (rs_received != n)
        tb_error($sformatf("%0d results after %0d cycles, expected %0d", rs_received,
                           n + RS_LATENCY + 2, n));
endtask
