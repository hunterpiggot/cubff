#!/usr/bin/env bash
# E010 verdict (pre-registration). Reads e009_off_rN (control) and
# e010_lean_rN (lean seasons).
#
# Run score = mean eff_families over the run's last 8 log rows.
# Soup score per arm = mean over its 4 repeats. Ratio = lean / control.
# Supported: ratio >= 1.5 in 5 or 6 of 6 soups. Refuted: 2 or fewer.
# Inconclusive: 3 or 4.
# Also printed, no verdict: lean runs that end with higher_entropy below 1.0
# over the last 8 rows (replicators lost). A soup of random programs scores
# very high on eff_families, so such runs inflate the ratio.
#
# Usage: experiments/e010_score.sh   (RUN_DIR defaults to ~/alife/runs)
set -euo pipefail
RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
SOUPS="2 7 10 11 12 15"
score() {  # file, column -> mean of the column over the last 8 rows
  [[ -f "$1" ]] || { echo missing; return; }
  tail -n 8 "$1" | awk -F, -v c="$2" '{ t += $c } END { printf "%.3f", t / NR }'
}
hits=0 done_soups=0 lost=0 lean_runs=0
printf '%-5s %-44s %-44s %8s %9s %7s  %s\n' soup off_r1..r4 lean_r1..r4 off_mean lean_mean ratio lean_end_entropy
for s in $SOUPS; do
  offs=() leans=() ents=()
  for r in 1 2 3 4; do
    offs+=("$(score "$RUN_DIR/e009_off_r${r}_seed${s}.csv" 5)")
    f="$RUN_DIR/e010_lean_r${r}_seed${s}.csv"
    leans+=("$(score "$f" 5)")
    e=$(score "$f" 4); ents+=("$e")
    if [[ "$e" != missing ]]; then
      lean_runs=$(( lean_runs + 1 ))
      awk -v e="$e" 'BEGIN { exit !(e < 1.0) }' && lost=$(( lost + 1 ))
    fi
  done
  res=$(awk -v a="${offs[*]}" -v b="${leans[*]}" 'BEGIN {
    n = split(a, x, " "); m = split(b, y, " "); so = 0; sn = 0
    for (i = 1; i <= n; i++) { if (x[i] == "missing" || y[i] == "missing") { print "nan nan nan"; exit } so += x[i]; sn += y[i] }
    printf "%.2f %.2f %.3f", so / n, sn / m, (sn / m) / (so / n) }')
  read -r om nm ratio <<< "$res"
  if [[ "$ratio" != nan ]]; then
    done_soups=$(( done_soups + 1 ))
    awk -v r="$ratio" 'BEGIN { exit !(r >= 1.5) }' && hits=$(( hits + 1 ))
  fi
  printf '%-5s %-44s %-44s %8s %9s %7s  %s\n' "$s" "${offs[*]}" "${leans[*]}" "$om" "$nm" "$ratio" "${ents[*]}"
done
echo
echo "Soups complete: $done_soups of 6. Ratio >= 1.5 in: $hits"
if (( done_soups == 6 )); then
  if (( hits >= 5 )); then echo "VERDICT: SUPPORTED"
  elif (( hits <= 2 )); then echo "VERDICT: REFUTED"
  else echo "VERDICT: INCONCLUSIVE"; fi
else
  echo "VERDICT: not all soups finished"
fi
echo "Replicators lost (end higher_entropy < 1.0): $lost of $lean_runs finished lean runs"
