#!/usr/bin/env bash
# E019: does the rarer of two badge groups climb back?
# Usage: e019_rebalance.sh BINARY E018_OUT_DIR OUT_DIR [JOBS]
# Rule fixed before the runs: see e019_score.py. 9 worlds (final E018 maps with
# exactly two large badge groups that never copy each other; soup 2 world 3 has
# three and is left out) x 3 arms x 3 repeats, 40,000 rounds each.
# Restartable: finished runs (OUT.dat) are skipped.
set -euo pipefail
bin=$1 maps=$2 out=$3 jobs=${4:-4}
mkdir -p "$out"
{
  for r in 1 2 3; do for w in 2_2 2_4 11_1 12_1 12_2 12_3 15_1 15_2 15_4; do
    s=${w%_*} m=${w#*_} k=0
    for arm in first second label; do
      k=$((k + 1)); name=$out/${arm}_soup${s}_w${m}_r$r
      [[ -e $name.dat ]] || echo "rebalance $arm 0.03 $((190000 + s * 1000 + m * 100 + k * 10 + r)) 40000 0.000244140625 $maps/on_soup${s}_r$m.dat $name"
    done
  done; done
} | xargs -P "$jobs" -L1 "$bin"
