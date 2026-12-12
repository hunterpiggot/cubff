#!/usr/bin/env bash
# Variety-measure check (after E009): does common_families stay low on soups
# with no real variety and steady on real plateau soups?
#
# For each saved E007c epoch-16,000 soup (seeds 2 7 10 11 12 15):
#   plateau   2,048 epochs of plain soup (bff_absorb, everything off), a log row
#             every 64 epochs -> row-to-row noise of each measure
#   shuffled / random / mono   known-answer soups (make_test_soups.py), one
#             row after 1 epoch (load epoch + 1)
# Family sizes of every row go to *.fam (CUBFF_FAMILY_DUMP) for the cutoff
# sensitivity table.
#
# Usage (repo root, after a build): experiments/measure_check.sh [OUT_DIR]
# RUN_DIR defaults to ~/alife/runs (needs ckpt/e007c_p1_seedN).
set -euo pipefail
RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
OUT=${1:-$RUN_DIR/measure_check}
BIN=${BIN:-bin/main}
SOUPS=${SOUPS:-"2 7 10 11 12 15"}
E0=${LOAD_EPOCH:-16000} LEN=${PLATEAU_EPOCHS:-2048}
mkdir -p "$OUT"
run() {  # name, soup file, max_epochs, seed
  CUBFF_FAMILY_DUMP=1 "$BIN" --lang bff_absorb --absorb_stats --stream 1 \
    --seed "$4" --load "$2" --max_epochs "$3" --print_interval 64 \
    --log "$OUT/$1.csv" --disable_output 2> "$OUT/$1.fam" > /dev/null
}
for s in $SOUPS; do
  src=$(printf '%s/ckpt/e007c_p1_seed%s/%010d.dat' "$RUN_DIR" "$s" "$E0")
  [[ -f "$src" ]] || { echo "missing $src"; exit 1; }
  python3 experiments/make_test_soups.py "$src" "$OUT/soups_$s"
  run "plateau_$s" "$src" $(( E0 + LEN )) "$s"
  for k in shuffled random mono; do
    run "${k}_$s" "$OUT/soups_$s/$k.dat" $(( E0 + 1 )) "$s"
  done
  echo "soup $s done"
done
python3 experiments/measure_summary.py "$OUT"
