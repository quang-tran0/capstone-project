// R8: signed INT8 extremes, every pair of edge values.
task automatic pe_extreme_test();
    int values[6] = '{-128, -127, -1, 0, 1, 127};
    pe_reset();
    foreach (values[i])
        foreach (values[j]) begin
            pe_step(0, 1, 1, 0, 0, 0, 0);                  // start from 0
            pe_step(0, 1, 0, values[i], values[j], 1, 1);  // single product
            pe_step(0, 1, 0, values[i], values[j], 1, 1);  // and its double
        end
endtask
