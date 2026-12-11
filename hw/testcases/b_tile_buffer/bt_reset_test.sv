// BF1, BF6: after reset no bank is full: wr_bank_ready = 1, rd_tile_valid = 0; reset
// in the middle of a ping-pong frees both banks and empties the read pipeline.
task automatic bt_reset_test();
    bt_reset();
    bt_write_tile(10);
    bt_write_tile(10);                        // both banks full
    repeat (4) bt_cycle(0, 0, '0, 0, 1, 3, 0, 0);
    bt_cycle(0, 0, '0, 0, 0, 0, 0, 1, 0);     // reset
    repeat (5) begin
        bt_idle();
        if (bt_rd_valid !== 1'b0) tb_error("data after reset");
    end
    bt_write_tile(10);
    bt_read_tile(10);
endtask
