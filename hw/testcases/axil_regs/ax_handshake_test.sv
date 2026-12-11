// AX8: address before data, data before address, both together, late bready and rready,
// and random back-to-back writes and reads checked against a register model.
task automatic ax_handshake_test();
    logic [31:0] d;
    int num_items = tb_plusarg_int("NUM_ITEMS", 200);
    logic [31:0] model [4];
    ax_reset();
    ax_write(AX_DIM_K, 11, 4'hF, 0, 5);      ax_expect(AX_DIM_K, 11, "address first");
    ax_write(AX_DIM_K, 22, 4'hF, 6, 0);      ax_expect(AX_DIM_K, 22, "data first");
    ax_write(AX_DIM_K, 33, 4'hF, 2, 2, 9);   ax_read(AX_DIM_K, d, 7);
    if (d !== 33) tb_error("late bready / rready");
    ax_reset();                              // the model starts from the reset values
    model = '{0, 0, 0, 0};
    for (int n = 0; n < num_items; n++) begin
        int r = $urandom_range(0, 3);
        logic [5:0] a = 6'(8 + 4 * r);
        logic [31:0] mask = (r == 0) ? 32'h7FF : (r == 2) ? 32'h7F : 32'hF;
        if ($urandom_range(0, 1)) begin
            logic [31:0] v = $urandom();
            ax_write(a, v, 4'hF, $urandom_range(0, 3), $urandom_range(0, 3), $urandom_range(0, 3));
            model[r] = v & mask;
        end
        else begin
            ax_read(a, d, $urandom_range(0, 3));
            if (d !== model[r]) tb_error($sformatf("read 0x%02h: %0h, expected %0h", a, d, model[r]));
        end
    end
endtask
