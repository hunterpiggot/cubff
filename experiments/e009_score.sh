#!/usr/bin/env bash
# E009 verdict (pre-registration + deviation 3). Reads e009_off_rN / e009_on_rN.
#
# Run score = mean eff_families over the run's last 8 log rows (deviation 3).
# Soup score per arm = mean over its 4 repeats. Ratio = on / off per soup.
# Supported: ratio >= 1.5 in 5 or 6 of 6 soups. Refuted: 2 or fewer.
# Inconclusive: 3 or 4.
# Promising flag: in at least 1 of the 24 all-on runs, multi_part_share
# >= 0.05 in each of the last 3 log rows.
#
# Usage: experiments/e009_score.sh   (RUN_DIR defaults to ~/alife/runs)
set -euo pipefail
RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
SOUPS="2 7 10 11 12 15"
score() {  # file -> mean of column 5 over the last 8 rows, or "missing"
  [[ -f "$1" ]] || { echo missing; return; }
  tail -n 8 "$1" | awk -F, '{ t += $5 } END { printf "%.3f", t / NR }'
}
hits=0 done_soups=0 promising=0
printf '%-5s %-44s %-44s %8s %8s %7s\n' soup off_r1..r4 on_r1..r4 off_mean on_mean ratio
for s in $SOUPS; do
  offs=() ons=()
  for r in 1 2 3 4; do
    offs+=("$(score "$RUN_DIR/e009_off_r${r}_seed${s}.csv")")
    f="$RUN_DIR/e009_on_r${r}_seed${s}.csv"
    ons+=("$(score "$f")")
    if [[ -f "$f" ]] && tail -n 3 "$f" | awk -F, 'BEGIN { ok = 1 } $9 + 0 < 0.05 { ok = 0 } END { exit !(ok && NR == 3) }'; then
      promising=$(( promising + 1 ))
    fi
  done
  res=$(awk -v a="${offs[*]}" -v b="${ons[*]}" 'BEGIN {
    n = split(a, x, " "); m = split(b, y, " "); so = 0; sn = 0
    for (i = 1; i <= n; i++) { if (x[i] == "missing" || y[i] == "missing") { print "nan nan nan"; exit } so += x[i]; sn += y[i] }
    printf "%.2f %.2f %.3f", so / n, sn / m, (sn / m) / (so / n) }')
  read -r om nm ratio <<< "$res"
  if [[ "$ratio" != nan ]]; then
    done_soups=$(( done_soups + 1 ))
    awk -v r="$ratio" 'BEGIN { exit !(r >= 1.5) }' && hits=$(( hits + 1 ))
  fi
  printf '%-5s %-44s %-44s %8s %8s %7s\n' "$s" "${offs[*]}" "${ons[*]}" "$om" "$nm" "$ratio"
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
echo "Promising flag: $promising of 24 all-on runs have multi_part_share >= 0.05 in each of their last 3 rows ($( (( promising >= 1 )) && echo PROMISING || echo not promising))"
