#!/usr/bin/env bash
# Score the revised E007 (lock switched on after takeover) against its
# pre-registered rule.
#
# Usage: experiments/e007c_score.sh
#
# Design: plain BFF runs to epoch 16,000 and the soup is saved; each seed with
# entropy above 1.0 there continues to epoch 24,000 in three arms.
#
# A seed is scored for an arm once the control log and that arm's log are
# finished (an arm still running shows NA). The three logs per seed:
#   e007c_off_seedN.csv (control), e007c_loose_seedN.csv, e007c_strict_seedN.csv
# For each branched seed and arm:
#   fam    body_families averaged over the log rows from epoch 20,033 to 24,001
#   end_H  higher_entropy in the last row
# Then, for strict vs control (the verdict) and loose vs control (secondary):
#   ratio = fam(arm) / fam(control), per seed
#   seeds with ratio > 1, median ratio, two-sided paired sign test,
#   seeds where the arm ended below entropy 1.0 ("replicators lost")
# Verdict rule: supported if most ratios > 1, median ratio >= 1.5 and sign
# test p < 0.05; refuted if median ratio < 1.5 with >= 8 seeds, or the strict
# arm ended below 1.0 in more than half of the seeds; inconclusive otherwise.
set -euo pipefail
RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
OUT="$RUN_DIR/e007c_scores.csv"
echo "seed,entropy_at_branch,fam_off,fam_loose,fam_strict,endH_off,endH_loose,endH_strict,ratio_loose,ratio_strict" > "$OUT"

arm_stats() {  # LOG -> "fam endH" or nothing if unfinished
  awk -F, 'NR > 1 { if ($1 > 20001 && $1 <= 24001) { n++; f += $13 } e = $1; h = $4 }
           END { if (e >= 24001 && n) printf "%.4f %s", f / n, h }' "$1"
}

shopt -s nullglob
for off in "$RUN_DIR"/e007c_off_seed[0-9]*.csv; do
  seed=$(basename "$off" .csv); seed=${seed#e007c_off_seed}
  loose="$RUN_DIR/e007c_loose_seed${seed}.csv"
  strict="$RUN_DIR/e007c_strict_seed${seed}.csv"
  a=$(arm_stats "$off"); b=""; c=""
  [[ -f "$loose" ]] && b=$(arm_stats "$loose")
  [[ -f "$strict" ]] && c=$(arm_stats "$strict")
  [[ -n "$a" ]] || continue
  [[ -n "$b" || -n "$c" ]] || continue
  b=${b:-NA NA}; c=${c:-NA NA}
  hb=$(awk -F, '$1 == 16001 { print $4 }' "$RUN_DIR/e007c_p1_seed${seed}.csv" 2> /dev/null || true)
  echo "$seed ${hb:-NA} $a $b $c" | awk '{
    rl = ($3 > 0 && $5 != "NA") ? sprintf("%.3f", $5 / $3) : "NA"
    rs = ($3 > 0 && $7 != "NA") ? sprintf("%.3f", $7 / $3) : "NA"
    printf "%s,%s,%s,%s,%s,%s,%s,%s,%s,%s\n", $1, $2, $3, $5, $7, $4, $6, $8, rl, rs }'
done | sort -t, -k1,1n >> "$OUT"

if command -v column > /dev/null; then column -s, -t "$OUT"; else cat "$OUT"; fi

summarise() {  # NAME RATIO_COLUMN ENDH_COLUMN
  awk -F, -v name="$1" -v rc="$2" -v hc="$3" '
    function choose(n, k,   r, i) { r = 1; for (i = 1; i <= k; i++) r = r * (n - k + i) / i; return r }
    NR > 1 {
      if ($hc == "NA") next
      total++
      if ($hc + 0 <= 1.0) lost++
      if ($rc == "NA") next
      n++; r[n] = $rc + 0
      if ($rc + 0 > 1) up++; else if ($rc + 0 < 1) down++
    }
    END {
      if (!total) { printf "\n%s: no branched seeds yet\n", name; exit }
      # median
      for (i = 1; i <= n; i++) for (j = i + 1; j <= n; j++) if (r[j] < r[i]) { t = r[i]; r[i] = r[j]; r[j] = t }
      med = n ? (n % 2 ? r[(n + 1) / 2] : (r[n / 2] + r[n / 2 + 1]) / 2) : 0
      # two-sided sign test on seeds with ratio != 1
      m = up + down; k = (up > down) ? up : down; p = 0
      for (i = k; i <= m; i++) p += choose(m, i)
      p = m ? 2 * p / (2 ^ m) : 1; if (p > 1) p = 1
      printf "\n%s vs control: %d branched seeds, ratio > 1 in %d, < 1 in %d, median ratio %.2f, sign test p = %.3f, arm ended below entropy 1.0 in %d of %d\n",
        name, total, up, down, med, p, lost, total
    }' "$OUT"
}
summarise strict 10 8
summarise loose 9 7
