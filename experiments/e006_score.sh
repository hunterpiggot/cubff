#!/usr/bin/env bash
# Score E006 (two fuels) logs against the pre-registered rule.
#
# Usage:   experiments/e006_score.sh PREFIX
# Example: experiments/e006_score.sh e006_treatment_seed
#
# For each finished seed prints:
#   scored          yes if higher_entropy crossed 1.0 before epoch 12,000 and
#                   is still above 1.0 at the end
#   minority_share  smaller of (push copies, pull copies) / both, summed over
#                   epochs 12,001 to 16,000
#   mixed           yes if minority_share >= 0.20
# plus the type counts in the last log row (second measurement).
set -euo pipefail
PREFIX=${1:?usage: e006_score.sh PREFIX}
RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
shopt -s nullglob
files=("$RUN_DIR/${PREFIX}"[0-9]*.csv)
(( ${#files[@]} )) || { echo "no finished logs for '$PREFIX' in $RUN_DIR"; exit 0; }
echo "seed,first_above_1,final_entropy,scored,push_copies,pull_copies,minority_share,mixed,common_types,top_share,push_only,pull_only,both"
printf '%s\n' "${files[@]}" | sort -V | while read -r f; do
  seed=$(basename "$f" .csv); seed=${seed#"$PREFIX"}
  awk -F, -v seed="$seed" '
    NR > 1 {
      if (first == "" && $4 + 0 > 1.0) first = $1
      if ($1 > 12001 && $1 <= 16001) { push += $5; pull += $6 }
      fe = $1; fh = $4; ct = $9; ts = $10; po = $11; lo = $12; bo = $13
    }
    END {
      if (fe < 16001) exit
      scored = (first != "" && first < 12000 && fh + 0 > 1.0) ? "yes" : "no"
      tot = push + pull
      ms = tot > 0 ? (push < pull ? push : pull) / tot : 0
      printf "%s,%s,%s,%s,%d,%d,%.4f,%s,%s,%s,%s,%s,%s\n", seed, first, fh, scored,
        push, pull, ms, (ms >= 0.20 ? "yes" : "no"), ct, ts, po, lo, bo
    }' "$f"
done | tee "$RUN_DIR/${PREFIX}_e006_scores.csv" | { if command -v column >/dev/null; then column -s, -t; else cat; fi; }
awk -F, '$4=="yes"{n++; if($8=="yes")m++} END{printf "\nscored seeds: %d   mixed: %d\n", n, m}' "$RUN_DIR/${PREFIX}_e006_scores.csv"
