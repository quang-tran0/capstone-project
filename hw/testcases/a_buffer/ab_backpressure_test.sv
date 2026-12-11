// BF4: random requests and rd_ready: the pipeline holds, no beat is lost,
// repeated or reordered.
task automatic ab_backpressure_test();
    ab_reset();
    for (int a = 0; a < 256; a++) ab_cycle(1, a, buf_random_beat(), 0, 0, 1);
    repeat (3000) ab_cycle(0, 0, '0, $urandom_range(0, 1), $urandom_range(0, 255),
                           $urandom_range(0, 3) == 0);
    ab_flush(50);
endtask
