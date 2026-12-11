// BF2, BF3: every address written once and read back in order with rd_ready = 1:
// one beat per cycle, the first one LATENCY = 3 edges after its request.
task automatic ab_fill_test();
    int first = -1, c = 0;
    ab_reset();
    for (int a = 0; a < AB_DEPTH; a++) ab_cycle(1, a, buf_random_beat(), 0, 0, 1);
    for (int a = 0; a < AB_DEPTH + BUF_LATENCY + 1; a++) begin
        if (first < 0 && ab_rd_valid) first = c;
        if (a > 0 && a < AB_DEPTH && !ab_req_ready) tb_error("rd_req_ready low without back-pressure");
        ab_cycle(0, 0, '0, a < AB_DEPTH, a, 1);
        c++;
    end
    if (first != BUF_LATENCY) tb_error($sformatf("first data at check %0d, expected %0d", first, BUF_LATENCY));
    if (ab_reads_out != AB_DEPTH) tb_error($sformatf("%0d reads answered, expected %0d", ab_reads_out, AB_DEPTH));
endtask
