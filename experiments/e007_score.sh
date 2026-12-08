#!/usr/bin/env bash
# Score E007 (lock and key) logs against the pre-registered rule.
#
# Usage:   experiments/e007_score.sh PREFIX
# Example: experiments/e007_score.sh e007_strict_seed
#
# For each finished seed prints:
#   scored           yes if higher_entropy crossed 1.0 before epoch 12,000 and
#                    is still above 1.0 at the end
#   mean_families    families of near-copies (bodies within 16 of 62 bytes of
#                    the family's first member) each holding >= 1% of a
#                    2,048-program sample, averaged over the log rows from
#                    epoch 12,033 to 16,001. THE VERDICT MEASURE.
#   mean_top_family  share held by the largest family, same rows
#   (mean_body_types, the exact-match count first planned, reads 0 and is
#    kept only for the record)
# The last line gives the arm mean of mean_families over scored seeds.
# Verdict (set 2026-12-07, before any E007 main run): supported if the strict
# arm's mean is at least 1.5 times the control arm's mean.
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
echo "seed,first_above_1,final_entropy,scored,mean_families,mean_top_family,mean_body_types,mean_lock_types,lock_changes" > "$OUT"
printf '%s\n' "${files[@]}" | sort -V | while read -r f; do
  seed=$(basename "$f" .csv); seed=${seed#"$PREFIX"}
  awk -F, -v seed="$seed" '
    NR > 1 {
      if (first == "" && $4 + 0 > 1.0) first = $1
      if ($1 > 12001 && $1 <= 16001) {
        n++; bt += $5; lt += $7; fam += $13; ftop += $14
        if (n > 1 && $8 != prev_lock) changes++
        prev_lock = $8
      }
      fe = $1; fh = $4
    }
    END {
      if (fe < 16001 || n == 0) exit
      scored = (first != "" && first < 12000 && fh + 0 > 1.0) ? "yes" : "no"
      printf "%s,%s,%s,%s,%.3f,%.4f,%.3f,%.3f,%d\n", seed, first, fh, scored,
        fam / n, ftop / n, bt / n, lt / n, changes
    }' "$f"
done >> "$OUT"
if command -v column >/dev/null; then column -s, -t "$OUT"; else cat "$OUT"; fi
awk -F, 'NR>1 && $4=="yes"{n++; s+=$5} END{printf "\nscored seeds: %d   arm mean of mean_families: %s\n", n, (n ? sprintf("%.2f", s / n) : "n/a")}' "$OUT"
