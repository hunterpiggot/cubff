#!/usr/bin/env bash
# E021: E019 again, but a program that does not itself copy is never copied. It
# stays on the map and takes up its spot, and failed copies do too, as in E019.
# Usage: e021_inert.sh BINARY E018_OUT_DIR OUT_DIR [JOBS]    (WORLDS=2_3 REPS=1: pilot)
# Same worlds, arms, repeats, seeds and rounds as e019_rebalance.sh. Rule fixed
# before the runs: see e021_score.py. Restartable: finished runs are skipped.
set -euo pipefail
bin=$1 maps=$2 out=$3 jobs=${4:-4}
mkdir -p "$out"
{
  for r in ${REPS:-1 2 3}; do for w in ${WORLDS:-2_2 2_4 11_1 12_1 12_2 12_3 15_1 15_2 15_4}; do
    s=${w%_*} m=${w#*_} k=0
    for arm in first second label; do
      k=$((k + 1)); name=$out/${arm}_soup${s}_w${m}_r$r
      [[ -e $name.dat ]] || echo "rebalance $arm 0.03 $((190000 + s * 1000 + m * 100 + k * 10 + r)) 40000 0.000244140625 $maps/on_soup${s}_r$m.dat $name inert"
    done
  done; done
} | xargs -P "$jobs" -L1 "$bin"
