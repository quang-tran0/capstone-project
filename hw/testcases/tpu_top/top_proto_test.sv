// A stream with tlast in a wrong place sets STATUS.PROTO_ERR, but the job still takes
// exactly its beats and produces its results; the next correct job clears nothing by
// itself and runs with PROTO_ERR = 0.
task automatic top_proto_test();
    top_reset();
    gc_make_job(6, 2, 1, 1);
    gc_stream[3].last = 1;                       // inside a ROW header
    top_run(100, 100, 1);
    gc_make_job(6, 2, 1, 1);
    gc_stream[gc_stream.size() - 1].last = 0;    // final tlast missing
    top_run(100, 100, 1);
    gc_make_job(6, 2, 1, 1);
    top_run();
endtask
