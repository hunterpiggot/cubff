#!/usr/bin/env bash
# Score E007 (lock and key) logs against the pre-registered rule.
#
# Usage:   experiments/e007_score.sh PREFIX
# Example: experiments/e007_score.sh e007_strict_seed
#
# For each finished seed prints:
#   scored           yes if higher_entropy crossed 1.0 before epoch 12,000 and
#                    is still above 1.0 at the end
#   mean_body_types  distinct 62-byte bodies each holding >= 1% of the soup,
#                    averaged over the log rows from epoch 12,033 to 16,001
#   diverse          yes if mean_body_types >= 2
# plus, over the same rows (reported, not part of the verdict):
#   mean_lock_types  distinct lock values each holding >= 1%
#   lock_changes     how many times the commonest lock value changed
set -euo pipefail
PREFIX=${1:?usage: e007_score.sh PREFIX}
RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
shopt -s nullglob
files=("$RUN_DIR/${PREFIX}"[0-9]*.csv)
(( ${#files[@]} )) || { echo "no finished logs for '$PREFIX' in $RUN_DIR"; exit 0; }
OUT="$RUN_DIR/${PREFIX}_e007_scores.csv"
echo "seed,first_above_1,final_entropy,scored,mean_body_types,diverse,mean_top_body_share,mean_lock_types,lock_changes" > "$OUT"
printf '%s\n' "${files[@]}" | sort -V | while read -r f; do
  seed=$(basename "$f" .csv); seed=${seed#"$PREFIX"}
  awk -F, -v seed="$seed" '
    NR > 1 {
      if (first == "" && $4 + 0 > 1.0) first = $1
      if ($1 > 12001 && $1 <= 16001) {
        n++; bt += $5; bs += $6; lt += $7
        if (n > 1 && $8 != prev_lock) changes++
        prev_lock = $8
      }
      fe = $1; fh = $4
    }
    END {
      if (fe < 16001 || n == 0) exit
      scored = (first != "" && first < 12000 && fh + 0 > 1.0) ? "yes" : "no"
      printf "%s,%s,%s,%s,%.3f,%s,%.4f,%.3f,%d\n", seed, first, fh, scored,
        bt / n, (bt / n >= 2 ? "yes" : "no"), bs / n, lt / n, changes
    }' "$f"
done >> "$OUT"
if command -v column >/dev/null; then column -s, -t "$OUT"; else cat "$OUT"; fi
awk -F, 'NR>1 && $4=="yes"{n++; if($6=="yes")m++} END{printf "\nscored seeds: %d   diverse: %d\n", n, m}' "$OUT"
