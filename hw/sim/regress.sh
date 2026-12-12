#!/usr/bin/env bash
# Run every entry of regress.list (or the file given with -f) with QuestaSim.
# Compiles once, runs each test with a fresh random seed, writes regress.rpt
# and exits non-zero if any run fails.
#
#   ./regress.sh                 full list
#   ./regress.sh -f my.list      another list
#   ./regress.sh pe_             only tests whose name starts with "pe_"
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

LIST=regress.list
if [[ ${1:-} == -f ]]; then LIST=$2; shift 2; fi
FILTER=${1:-}

mkdir -p log
if ! make --no-print-directory build > log/regress_build.log 2>&1; then
    cat log/regress_build.log; echo "BUILD FAILED"; exit 1
fi

pass=0; fail=0; report=()
while read -r test runs opts; do
    [[ -z $test || $test == \#* ]] && continue
    [[ -n $FILTER && $test != "$FILTER"* ]] && continue
    for ((r = 0; r < runs; r++)); do
        seed=$(( (RANDOM << 15 | RANDOM) % 1000000 ))
        tag=$(echo "$opts" | tr -d ' ' | sed 's/-g//g; s/+//g; s/=//g')
        log="log/${test}${tag:+_$tag}_${seed}.log"
        start=$SECONDS
        if make --no-print-directory run TESTNAME="$test" SEED="$seed" \
                RUNARG="$opts" LOG="$log" > /dev/null 2>&1; then
            status=PASS; ((pass++))
        else
            status=FAIL; ((fail++))
        fi
        line=$(printf '%-4s %-22s seed=%-7s %4ss  %-34s %s' \
               "$status" "$test" "$seed" "$((SECONDS - start))" "$opts" "$log")
        echo "$line"; report+=("$line")
    done
done < <(tr -d '\r' < "$LIST")   # tolerate CRLF list files

{
    printf '%s\n' "${report[@]}"
    echo "----"
    echo "PASSED $pass  FAILED $fail"
} > regress.rpt
echo "----"
echo "PASSED $pass  FAILED $fail   (report: hw/sim/regress.rpt)"
(( fail == 0 && pass > 0 ))
