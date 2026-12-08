#!/usr/bin/env bash
# E009 calibration gate (pre-registered). Reads the e009_cal_r1..r4 logs.
#
# Passes when, for every one of the 6 soups:
#   - the score (effective number of length-fair running-code families) of
#     the saved soup itself (first log row, epoch 16,001) is above 2 and
#     below 1,000, and
#   - the 4 repeats' scores at their last row are each within 20% of the
#     4 repeats' mean.
# Also prints the E009 speed benchmark (all-on vs all-off seconds) and the
# pre-registered length-cap rule (more than 3 times slower: cap 256).
#
# Usage: experiments/e009_gate.sh   (RUN_DIR defaults to ~/alife/runs)
set -euo pipefail
RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
SOUPS="2 7 10 11 12 15"
pass=1
printf '%-5s %12s %10s %10s %10s %10s %8s %8s  %s\n' soup saved_score r1 r2 r3 r4 mean max_dev verdict
for s in $SOUPS; do
  saved= ; finals=()
  for r in 1 2 3 4; do
    f="$RUN_DIR/e009_cal_r${r}_seed${s}.csv"
    if [[ ! -f "$f" ]]; then finals+=(missing); continue; fi
    [[ -z "$saved" ]] && saved=$(awk -F, 'NR == 2 { print $5 }' "$f")
    finals+=("$(tail -n 1 "$f" | cut -d, -f5)")
  done
  line=$(printf '%s ' "${finals[@]}")
  verdict=$(awk -v saved="${saved:-missing}" -v vals="$line" 'BEGIN {
    n = split(vals, v, " "); bad = (saved == "missing"); sum = 0
    for (i = 1; i <= n; i++) { if (v[i] == "missing") bad = 1; sum += v[i] }
    if (bad || n != 4) { printf "nan nan INCOMPLETE"; exit }
    mean = sum / n; dev = 0
    for (i = 1; i <= n; i++) { d = (v[i] - mean) / mean; if (d < 0) d = -d; if (d > dev) dev = d }
    ok = (saved + 0 > 2 && saved + 0 < 1000 && dev <= 0.20)
    printf "%.2f %.3f %s", mean, dev, (ok ? "PASS" : "FAIL") }')
  read -r mean dev v <<< "$verdict"
  [[ "$v" == PASS ]] || pass=0
  printf '%-5s %12s %10s %10s %10s %10s %8s %8s  %s\n' "$s" "${saved:-missing}" "${finals[@]}" "$mean" "$dev" "$v"
done
echo
if (( pass )); then echo "GATE: PASS (all 6 soups)"; else echo "GATE: NOT PASSED"; fi

echo
off=$(awk -F, '$1 == 2 { v = $2 } END { print v }' "$RUN_DIR/e009_bench_off_seed_seconds.csv" 2>/dev/null || true)
on=$(awk -F, '$1 == 2 { v = $2 } END { print v }' "$RUN_DIR/e009_bench_on_seed_seconds.csv" 2>/dev/null || true)
if [[ -n "$off" && -n "$on" ]]; then
  awk -v off="$off" -v on="$on" 'BEGIN {
    r = on / off
    printf "Benchmark (1,000 epochs, soup 2): all-off %d s, all-on %d s, ratio %.2f\n", off, on, r
    printf "Length cap rule: %s\n", (r > 3 ? "more than 3 times slower: use cap 256 (E009_MAX_LEN=256)" : "keep cap 512") }'
else
  echo "Benchmark: not finished yet"
fi
