// LD7, LD8: tlast checks. Missing final tlast, tlast inside a COL packet, tlast on a
// header beat and tlast inside a ROW section are protocol errors; the loader still
// consumes exactly the beats of the job. proto_err clears at the next start.
task automatic ld_proto_test();
    int n;
    ld_reset();
    ld_make_job(4, 2, 2, 1, 1);
    ld_stream[ld_stream.size() - 1].last = 0;            // final tlast missing
    ld_run(100, 100, 0, 1);
    ld_make_job(4, 2, 2, 1, 0);
    ld_stream[ld_stream.size() - 3].last = 1;            // inside the last COL packet
    ld_run(100, 100, 0, 1);
    ld_make_job(4, 1, 1, 1, 0);
    ld_stream[1].last = 1;                               // ROW header beat
    ld_run(100, 100, 0, 1);
    ld_make_job(4, 2, 1, 1, 0);
    ld_stream[5].last = 1;                               // first A beat of row tile 0
    ld_run(100, 100, 0, 1);
    ld_make_job(4, 2, 2, 1, 1);                          // clean job: error cleared
    ld_run();
endtask
