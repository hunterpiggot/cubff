#!/usr/bin/env bash
# Runs the neighbour-copy scout: 3 worlds x 3 death rates x 5 starting soups.
# Usage: neighbour_copy_scout.sh BINARY SAMPLE_DIR OUT_DIR [EPOCHS] [SIDE] [JOBS]
# SAMPLE_DIR holds sample_seed<soup>.dat (results/E012 on claude/project-thread-bs66d7).
set -euo pipefail
bin=$1 samples=$2 out=$3 epochs=${4:-20000} side=${5:-256} jobs=${6:-4}
mkdir -p "$out"
for soup in 2 7 11 12 15; do
  for death in 0.01 0.03 0.1; do
    for world in "other map" "self map" "other mixed"; do
      read -r mode place <<<"$world"
      name=$out/${mode}_${place}_d${death}_soup$soup
      [ -e "$name.idle" ] || echo "run $mode $place $death $soup $epochs $side 0.000244140625 $samples/sample_seed$soup.dat $name"
    done
  done
done | xargs -P "$jobs" -L1 "$bin"
