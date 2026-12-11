// BF6, BF9: commit and release in the same cycle; commit with no free bank and
// release with no full bank are ignored; writes with no free bank do not change the
// full banks.
task automatic bt_flags_test();
    bt_reset();
    bt_cycle(0, 0, '0, 0, 0, 0, 1, 1);          // release while empty: ignored
    bt_write_tile(4);
    bt_write_tile(4);                           // both full
    bt_cycle(1, 0, buf_random_beat(), 1, 0, 0, 0, 1);   // write + commit while full: ignored
    bt_read_tile(4);                            // tile 0 intact
    bt_write_tile(4);                           // refill the freed bank: both full again
    bt_write_tile(3);                           // both full: writes and commit ignored
    repeat (3) bt_cycle(0, 0, '0, 1, 0, 0, 1, 1);   // commit + release together
    bt_read_tile(4);
    bt_read_tile(3);
endtask
