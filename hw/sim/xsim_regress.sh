#!/usr/bin/env bash
# Run every entry of hw/sim/regress.list with Vivado xsim on Windows (Git Bash).
# Same pass rule as hw/sim/Makefile `run`: a "TEST PASSED" line and no "[SVA]" line.
# Usage: hw/sim/xsim_regress.sh <repo root> <report file>   (from the repo root)
# VIVADO_BIN: folder of xvlog/xelab/xsim (default C:/Xilinx/2025.1/Vivado/bin). ONLY=<regex>
# runs only the matching tests. Logs: hw/sim/xsim/rlog/ (ignored by git).
# COV=1: also collect code coverage (statement, branch, condition, toggle). Every snapshot
# accumulates the coverage of all its runs in hw/sim/xsim/cov/xsim.codeCov/<snapshot>; at the end
# xcrg writes one HTML report per snapshot, hw/sim/xsim/cov_reports/<snapshot>/codeCoverageReport/
# (xcrg 2025.1 crashes when it merges snapshots of different parameters).
# hw/sim/xsim_cov_summary.py turns a report into a CSV per module.
set -uo pipefail
REPO=$1
REPORT=$2
HW="$REPO/hw"
WORK="$HW/sim/xsim"
BIN=${VIVADO_BIN:-C:/Xilinx/2025.1/Vivado/bin}
mkdir -p "$WORK/rlog"
cd "$WORK"

mapfile -t RTL < <(sed -e 's://.*::' -e '/^[[:space:]]*$/d' "$HW/rtl/rtl.f" | sed "s:^:$HW/rtl/:")
mapfile -t SVA < <(sed -e 's://.*::' -e '/^[[:space:]]*$/d' "$HW/sva/sva.f" | sed "s:^:$HW/sva/:")

echo "compile: $(date '+%F %T')"
"$BIN/xvlog" -sv -i "$HW/testcases" "${RTL[@]}" "${SVA[@]}" "$HW/tb/testbench.sv" \
    > rlog/xvlog.log 2>&1 || { echo "COMPILE FAILED"; tail -20 rlog/xvlog.log; exit 1; }

CC=()
if [[ ${COV:-0} == 1 ]]; then
    rm -rf cov cov_reports
    CC=(-cc_type sbct -cov_db_dir cov)
fi

declare -A SNAP
snap_for() {   # sets SNAPNAME for option string $1 (elaborated once per configuration)
    local opts=$1 tag
    tag=$(echo "$opts" | tr -d ' ' | sed 's/-g//g; s/=//g')
    tag=snap_${tag:-default}
    if [[ -z ${SNAP[$tag]:-} ]]; then
        : > rlog/$tag.opt
        for o in $opts; do echo "-generic_top ${o#-g}" >> rlog/$tag.opt; done
        local cc=()
        [[ ${#CC[@]} -gt 0 ]] && cc=("${CC[@]}" -cov_db_name "$tag")
        if "$BIN/xelab" -debug typical "${cc[@]}" -f rlog/$tag.opt testbench sva_bind -s $tag \
                -log rlog/xelab_$tag.log > /dev/null 2>&1; then
            SNAP[$tag]=$tag
        else
            echo "ELAB FAILED $tag"; SNAP[$tag]=FAILED
        fi
    fi
    SNAPNAME=${SNAP[$tag]}
}

pass=0; fail=0; lines=()
while read -r test runs opts; do
    [[ -z $test || $test == \#* ]] && continue
    [[ -n ${ONLY:-} && ! $test =~ $ONLY ]] && continue
    snap_for "$opts"; snap=$SNAPNAME
    for ((r = 0; r < runs; r++)); do
        seed=$(( (RANDOM << 15 | RANDOM) % 1000000 ))
        tag=$(echo "$opts" | tr -d ' ' | sed 's/-g//g; s/=//g')
        log="rlog/${test}${tag:+_$tag}_${seed}.log"
        extra=""
        case $test in
            gt_vector_test|top_vector_test) extra=' -testplusarg "GT_VECTORS=../../testcases/gemm_tile/vectors/gemm_tile_vectors.txt"' ;;
            rs_vector_test) extra=' -testplusarg "RS_VECTORS=../../testcases/rescale_unit/vectors/rescale_vectors.txt"' ;;
        esac
        start=$SECONDS
        status=FAIL
        if [[ $snap != FAILED ]]; then
            printf 'run all\nquit\n' > rlog/run.tcl
            cmd //c "$BIN/xsim.bat $snap -sv_seed $seed -testplusarg \"TESTNAME=$test\"$extra -tclbatch rlog/run.tcl -log $log" \
                > /dev/null 2>&1
            if grep -q 'TEST PASSED' "$log" 2>/dev/null && ! grep -q 'TEST FAILED' "$log" \
               && ! grep -q '\[SVA\]' "$log"; then status=PASS; fi
        fi
        if [[ $status == PASS ]]; then ((pass++)); else ((fail++)); fi
        line=$(printf '%-4s %-24s seed=%-7s %4ss  %s' "$status" "$test" "$seed" "$((SECONDS - start))" "$opts")
        echo "$line"; lines+=("$line")
    done
done < <(tr -d '\r' < "$HW/sim/regress.list")

{
    printf '%s\n' "${lines[@]}"
    echo "----"
    echo "PASSED $pass  FAILED $fail"
} > "$REPORT"
echo "----"; echo "PASSED $pass  FAILED $fail   end: $(date '+%F %T')"

if [[ ${COV:-0} == 1 ]]; then
    for t in "${!SNAP[@]}"; do
        [[ ${SNAP[$t]} == FAILED ]] && continue
        "$BIN/xcrg" -cov_db_dir cov -cov_db_name "$t" -report_dir "cov_reports/$t" \
            -report_format html -log "rlog/xcrg_$t.log" > /dev/null 2>&1 || echo "XCRG FAILED $t"
    done
    echo "coverage reports: $WORK/cov_reports/<snapshot>/codeCoverageReport/dashboard.html"
fi
