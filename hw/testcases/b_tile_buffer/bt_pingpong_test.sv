// BF6-BF8: the loader writes tile n+1 while the controller reads tile n; each read
// sees its own tile. Several tiles of different lengths, up to K = 1536.
task automatic bt_pingpong_test();
    int ks [6] = '{1536, 384, 32, 1536, 14, 384};
    int w = 0, r = 0, wa = 0, ra = 0, guard = 0;
    bt_reset();
    // write and read run in the same cycles: write the next tile, read the current one
    while (r < 6) begin
        bit wr = (w < 6) && bt_bank_ready;
        bit rd = (r < w) && bt_tile_valid && (ra < ks[r]);
        bit rel = (r < w) && bt_tile_valid && (ra == ks[r]) && bt_expect.size() == 0;
        int this_ra = ra;
        int start = bt_reqs_taken;
        bt_cycle(wr, wa, buf_random_beat(), wr && wa == ks[w] - 1, rd, this_ra, rel,
                 $urandom_range(0, 3) != 0);
        if (wr) begin
            wa++;
            if (wa == ks[w]) begin w++; wa = 0; end
        end
        if (bt_reqs_taken != start) ra++;
        if (rel) begin r++; ra = 0; end
        if (++guard > 40000) begin tb_error("ping-pong does not finish"); return; end
    end
endtask
