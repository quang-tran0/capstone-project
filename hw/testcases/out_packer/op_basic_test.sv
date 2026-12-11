// OP2-OP5: small jobs without stalls: beat order and contents, tlast only on the last
// beat of the job, one done pulse, busy falls; then jobs of 1 tile and of 2 x 3 x 2 tiles.
task automatic op_basic_test();
    op_reset();
    op_run(1, 1, 1);
    op_run(2, 3, 2);
    op_run(3, 1, 1, 100, 100, 30);
endtask
