#!/usr/bin/env bash
# E010 verdict, revised measure (deviation, Dec 10, before any E010 run).
# Reads e010_ctl_rN (control) and e010_lean_rN (lean seasons).
#
# Run score = mean common_families (families holding >= 1% of the sample,
# column found by name) over the run's last 8 log rows. A run whose mean
# higher_entropy over those rows is below 1.0 (replicators gone; random and
# shuffled soups sit near 0, plateau soups at 4 to 6) scores 0.
# Soup score per arm = mean of its 4 repeats. Ratio = lean / control.
# Supported: ratio >= 1.5 in 5 or 6 of 6 soups. Refuted: 2 or fewer.
# Inconclusive: 3 or 4. Old eff_families ratio printed too, no verdict.
#
# Usage: experiments/e010_score2.sh   (RUN_DIR defaults to ~/alife/runs)
set -euo pipefail
RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
SOUPS="2 7 10 11 12 15"
score() {  # file, column name -> guarded mean over the last 8 rows
  [[ -f "$1" ]] || { echo missing; return; }
  awk -F, -v name="$2" '
    NR == 1 { for (i = 1; i <= NF; i++) { if ($i == name) c = i; if ($i == "higher_entropy") e = i }; next }
    { v[NR % 8] = $c; h[NR % 8] = $e; n = NR - 1 }
    END { if (!c || n < 8) { print "missing"; exit }
          for (k = 0; k < 8; k++) { t += v[k]; th += h[k] }
          printf "%.3f", (th / 8 < 1.0) ? 0 : t / 8 }' "$1"
}
hits=0 done_soups=0
printf '%-5s %-30s %-30s %7s %7s %6s %9s\n' soup ctl_r1..r4 lean_r1..r4 ctl lean ratio old_ratio
for s in $SOUPS; do
  c=() l=() co=() lo=()
  for r in 1 2 3 4; do
    c+=("$(score "$RUN_DIR/e010_ctl_r${r}_seed${s}.csv" common_families)")
    l+=("$(score "$RUN_DIR/e010_lean_r${r}_seed${s}.csv" common_families)")
    co+=("$(score "$RUN_DIR/e010_ctl_r${r}_seed${s}.csv" eff_families)")
    lo+=("$(score "$RUN_DIR/e010_lean_r${r}_seed${s}.csv" eff_families)")
  done
  ratio() { awk -v a="$1" -v b="$2" 'BEGIN { n = split(a, x, " "); split(b, y, " "); so = sn = 0
    for (i = 1; i <= n; i++) { if (x[i] == "missing" || y[i] == "missing") { print "nan nan nan"; exit } so += x[i]; sn += y[i] }
    printf "%.2f %.2f %.3f", so / n, sn / n, (so > 0 ? (sn / n) / (so / n) : 0) }'; }
  read -r cm lm rt <<< "$(ratio "${c[*]}" "${l[*]}")"
  read -r _ _ ort <<< "$(ratio "${co[*]}" "${lo[*]}")"
  if [[ "$rt" != nan ]]; then
    done_soups=$(( done_soups + 1 ))
    awk -v r="$rt" 'BEGIN { exit !(r >= 1.5) }' && hits=$(( hits + 1 ))
  fi
  printf '%-5s %-30s %-30s %7s %7s %6s %9s\n' "$s" "${c[*]}" "${l[*]}" "$cm" "$lm" "$rt" "$ort"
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
