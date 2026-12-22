#!/usr/bin/env bash
# Runs kind_origin on the six E017 recycle soups, start (48,000) against 49,152.
# CPU only, at low priority, so it can run beside a GPU job.
set -euo pipefail
cd "$(dirname "$0")/.."
SRC_DIR=${SRC_DIR:-$HOME/alife/runs/e010_soups}
RUN_DIR=${RUN_DIR:-$HOME/alife/runs_e017}
OUT=${OUT:-$RUN_DIR/kind_origin}
mkdir -p "$OUT"
g++ -O2 -std=c++17 -pthread experiments/kind_origin.cc -o "$OUT/kind_origin"
for x in 2:push 7:push 10:pull 11:pull 12:pull 15:pull; do
  s=${x%:*}
  nice -n 19 "$OUT/kind_origin" "$SRC_DIR/e010_ctl_r1_seed$s/0000048000.dat" \
    "$RUN_DIR/recycle_soup$s/0000049152.dat" "${x#*:}" > "$OUT/soup$s.txt"
  echo "soup $s done"
done
