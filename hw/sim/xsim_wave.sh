#!/usr/bin/env bash
# Run one test of the common testbench with the Vivado simulator (xsim) and
# open its waveform.
#
#   hw/sim/xsim_wave.sh <test name> [--batch] [PARAM=value ...]
#   hw/sim/xsim_wave.sh sa_clear_test SA_ROWS=3 SA_COLS=5
#
# Default: opens the Vivado GUI with the signals of the tested block (wave_pe.tcl,
# wave_fifo.tcl, wave_sa.tcl, wave_skew.tcl or wave_drain.tcl, chosen from the test-name prefix). --batch runs
# without GUI and only writes the .wdb, which can be opened later with:
#   xsim --gui hw/sim/xsim/<test>.wdb
set -euo pipefail

TEST=${1:?usage: xsim_wave.sh <test name> [--batch] [PARAM=value ...]}
shift
MODE=
GENERICS=()
for arg in "$@"; do
    case $arg in
        --batch) MODE=--batch ;;
        *=*)     GENERICS+=(-generic_top "$arg") ;;
        *)       echo "Unknown argument '$arg'" >&2; exit 1 ;;
    esac
done

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
HW=$(cd "$HERE/.." && pwd)
VIVADO_BIN=${VIVADO_BIN:-$(dirname "$(command -v xvlog 2>/dev/null || echo "$HOME/Source/2025.1/Vivado/bin/xvlog")")}

# Official RTL in compile order (hw/rtl/rtl.f), the protocol checkers (hw/sva/sva.f, top
# module sva_bind), then the testbench.
mapfile -t RTL < <(sed -e 's://.*::' -e '/^[[:space:]]*$/d' "$HW/rtl/rtl.f" | sed "s:^:$HW/rtl/:")
mapfile -t SVA < <(sed -e 's://.*::' -e '/^[[:space:]]*$/d' "$HW/sva/sva.f" | sed "s:^:$HW/sva/:")

case $TEST in
    pe_*)   WAVE=wave_pe.tcl ;;
    fifo_*) WAVE=wave_fifo.tcl ;;
    sa_*)   WAVE=wave_sa.tcl ;;
    skew_*) WAVE=wave_skew.tcl ;;
    drain_*) WAVE=wave_drain.tcl ;;
    *) echo "Unknown test prefix in '$TEST' (expected pe_, fifo_, sa_, skew_ or drain_)" >&2; exit 1 ;;
esac

WORK="$HERE/xsim"
mkdir -p "$WORK"
cd "$WORK"

"$VIVADO_BIN/xvlog" -sv -i "$HW/testcases" "${RTL[@]}" "${SVA[@]}" "$HW/tb/testbench.sv" > xvlog.log
"$VIVADO_BIN/xelab" -debug typical "${GENERICS[@]}" testbench sva_bind -s "tb_$TEST" > "xelab_$TEST.log"

if [[ $MODE == --batch ]]; then
    printf 'log_wave -recursive *\nrun all\nquit\n' > "run_$TEST.tcl"
    "$VIVADO_BIN/xsim" "tb_$TEST" -testplusarg "TESTNAME=$TEST" -wdb "$TEST.wdb" \
        -tclbatch "run_$TEST.tcl" -log "xsim_$TEST.log"
    grep -q 'TEST PASSED' "xsim_$TEST.log"
    ! grep -q '\[SVA\]' "xsim_$TEST.log"
else
    "$VIVADO_BIN/xsim" "tb_$TEST" -testplusarg "TESTNAME=$TEST" -gui -wdb "$TEST.wdb" \
        -tclbatch "$HERE/$WAVE" -log "xsim_$TEST.log" &
    echo "Opened xsim GUI for $TEST (log: $WORK/xsim_$TEST.log)"
fi
