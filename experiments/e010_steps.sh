#!/usr/bin/env bash
# E010 lean budget (pre-registered rule). Reads the e010_steps runs.
#
# Each meeting is filed by the step at which its last write from one program
# into the other landed (columns w1..w8192, powers of two; w_none = no such
# write). Lean budget = median over meetings that have such a write, over
# all six soups together, rounded down to a power of two = the lower edge of
# the bucket holding the median.
#
# With all six soups measured, the budget is saved to
# $RUN_DIR/e010_lean_budget, which the e010_lean_rN queue entries read.
#
# Usage: experiments/e010_steps.sh   (RUN_DIR defaults to ~/alife/runs)
set -euo pipefail
RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
files=()
for s in 2 7 10 11 12 15; do
  f="$RUN_DIR/e010_steps_seed${s}.csv"
  [[ -f "$f" ]] && files+=("$f") || echo "missing: $f"
done
(( ${#files[@]} > 0 )) || { echo "no e010_steps logs found"; exit 1; }
awk -F, -v budget_file="$RUN_DIR/e010_lean_budget" '
  FNR == 1 { next }
  { for (b = 0; b < 14; b++) { h[FILENAME, b] += $(19 + b); all[b] += $(19 + b) }
    none[FILENAME] += $33; seen[FILENAME] = 1 }
  function med(arr, pre,   b, tot, run) {
    tot = 0; for (b = 0; b < 14; b++) tot += arr[pre b]
    if (tot == 0) return -1
    run = 0; for (b = 0; b < 14; b++) { run += arr[pre b]; if (2 * run >= tot) return b }
  }
  END {
    printf "%-28s %10s %10s  %s\n", "soup log", "writes", "no_write", "meetings per bucket w1..w8192"
    for (f in seen) {
      tot = 0; line = ""
      for (b = 0; b < 14; b++) { tot += h[f, b]; line = line " " h[f, b] }
      n = split(f, p, "/")
      printf "%-28s %10d %10d %s   (own median bucket: %d steps)\n", p[n], tot, none[f], line, 2 ^ med(h, f SUBSEP)
    }
    m = med(all, "")
    tot = 0; within = 0
    for (b = 0; b < 14; b++) { tot += all[b]; if (b < m) within += all[b] }
    printf "\nLEAN BUDGET (all soups together): %d steps\n", 2 ^ m
    printf "Meetings whose last cross write lands before step %d: %.1f%% of those that write across\n", 2 ^ m, 100 * within / tot
    print 2 ^ m > budget_file
  }' "${files[@]}"
if (( ${#files[@]} == 6 )); then
  echo "Saved to $RUN_DIR/e010_lean_budget (the e010_lean_rN runs read it)"
else
  rm -f "$RUN_DIR/e010_lean_budget"
  echo "WARNING: only ${#files[@]} of 6 soups measured; the budget is not final and was not saved"
fi
