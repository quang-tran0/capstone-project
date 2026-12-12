#!/usr/bin/env bash
# Run every entry of uvm_regress.list (or the file given with -f) with xsim.
# Compiles once, runs each test with a fresh random seed, writes uvm_regress.rpt
# and exits non-zero if any run fails.
#
#   ./uvm_regress.sh                 full list
#   ./uvm_regress.sh -f my.list      another list
#   ./uvm_regress.sh agent_          only tests whose name starts with "agent_"
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

LIST=uvm_regress.list
if [[ ${1:-} == -f ]]; then LIST=$2; shift 2; fi
FILTER=${1:-}

mkdir -p log
if ! make --no-print-directory uvm-build > log/uvm_regress_build.log 2>&1; then
    tail -20 log/uvm_regress_build.log; echo "BUILD FAILED"; exit 1
fi

pass=0; fail=0; report=()
while read -r test runs _; do
    [[ -z $test || $test == \#* ]] && continue
    [[ -n $FILTER && $test != "$FILTER"* ]] && continue
    for ((r = 0; r < runs; r++)); do
        seed=$(( (RANDOM << 15 | RANDOM) % 1000000 ))
        log="log/uvm_${test}_${seed}.log"
        start=$SECONDS
        if make --no-print-directory uvm-run UVM_TEST="$test" SEED="$seed" \
                UVM_LOG="$log" > /dev/null 2>&1; then
            status=PASS; ((pass++))
        else
            status=FAIL; ((fail++))
        fi
        line=$(printf '%-4s %-26s seed=%-7s %4ss  %s' \
               "$status" "$test" "$seed" "$((SECONDS - start))" "$log")
        echo "$line"; report+=("$line")
    done
done < <(tr -d '\r' < "$LIST")   # tolerate CRLF list files

{
    printf '%s\n' "${report[@]}"
    echo "----"
    echo "PASSED $pass  FAILED $fail"
} > uvm_regress.rpt
echo "----"
echo "PASSED $pass  FAILED $fail   (report: hw/sim/uvm_regress.rpt)"
(( fail == 0 && pass > 0 ))
