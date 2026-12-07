// RS2, RS3, RS6: every shift in [-16, 61], rounding ties, field extremes,
// 32-bit overflow on both sides, out-of-range shift and acc.
task automatic rs_corner_test();
    int t = 0;
    longint accs [6] = '{0, 1, -1, 33554431, -33554432, 12345};
    rs_reset();
    // every shift, unit scale and extreme scales
    for (int s = -16; s <= 61; s++)
        foreach (accs[a]) begin
            int s_row = s - 16;          // n_col = 16
            rs_stim.push_back(rs_elem(accs[a], 1, s_row, 1, 16, 0, t++));
            rs_stim.push_back(rs_elem(accs[a], 1048575, s_row, 127, 16, -5, t++));
            rs_stim.push_back(rs_elem(accs[a], 0, s_row, 127, 16, 77, t++));
        end
    // rounding ties: acc * m = k * 2**s +/- 2**(s-1), and one off either side
    for (int s = 1; s <= 24; s++)
        for (int k = -2; k <= 2; k++)
            for (int d = -1; d <= 1; d++) begin
                longint acc = k * (64'sd1 <<< s) + (64'sd1 <<< (s - 1)) + d;
                rs_stim.push_back(rs_elem(acc, 1, s, 1, 0, 0, t++));
                rs_stim.push_back(rs_elem(-acc, 1, s, 1, 0, 0, t++));
            end
    // bias extremes and 32-bit overflow on both sides
    rs_stim.push_back(rs_elem(0, 0, 0, 0, 0, 2147483647, t++));
    rs_stim.push_back(rs_elem(0, 0, 0, 0, 0, -2147483648, t++));
    rs_stim.push_back(rs_elem(1, 1, 0, 1, 0, 2147483647, t++));        // +1 over
    rs_stim.push_back(rs_elem(-1, 1, 0, 1, 0, -2147483648, t++));      // -1 under
    rs_stim.push_back(rs_elem(32767, 1, -16, 1, 0, 0, t++));           // 2**31 - 2**16
    rs_stim.push_back(rs_elem(32768, 1, -16, 1, 0, 0, t++));           // 2**31: over
    rs_stim.push_back(rs_elem(-32768, 1, -16, 1, 0, 0, t++));          // -2**31: fits
    rs_stim.push_back(rs_elem(33554431, 1048575, -16, 127, 0, 0, t++)); // huge
    // shift out of range, acc out of range
    rs_stim.push_back(rs_elem(5, 1, -17, 1, 0, 0, t++));
    rs_stim.push_back(rs_elem(5, 1, 63, 1, 31, 0, t++));
    rs_stim.push_back(rs_elem(5, 1, -64, 1, 0, 0, t++));
    rs_stim.push_back(rs_elem(5, 1, 31, 1, 31, 0, t++));               // s = 62
    rs_stim.push_back(rs_elem(33554432, 1, 10, 1, 0, 0, t++));
    rs_stim.push_back(rs_elem(-33554433, 1, 10, 1, 0, 0, t++));
    rs_stim.push_back(rs_elem(-2147483648, 1, 10, 1, 0, 0, t++));
    rs_run();
    $display("  checked %0d corner elements", rs_received);
    // Worked example of the spec (guide 7.4): acc = -26375, m_x = 76, n_x = 12,
    // m_w = 80, n_w = 16, bias = -1202 -> C = -40352 (-0.615723 in Q.16).
    rs_stim.push_back(rs_elem(-26375, 76, -4, 80, 16, -1202, 255));
    if (rs_model(rs_stim[0]).c !== -32'sd40352) tb_error("SV model disagrees with the worked example");
    rs_run();
endtask
