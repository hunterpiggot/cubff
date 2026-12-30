#!/usr/bin/env bash
# E022: E021's block split in two, and E019 watched. nofull: only full freeloaders
# are never copied. nohalf: only half freeloaders are never copied. watch: E019
# itself (nothing blocked), logging who copies whom; no chance control needed.
# Usage: e022_split.sh BINARY MAP_DIR OUT_DIR [JOBS]    (WORLDS=2_3 REPS=1: pilot)
# Same worlds, arms, repeats, seeds and rounds as e019_rebalance.sh. Rule fixed
# before the runs: see e022_score.py. Restartable: finished runs are skipped.
set -euo pipefail
bin=$1 maps=$2 out=$3 jobs=${4:-4}
mkdir -p "$out"/{nofull,nohalf,watch}
{
  for how in ${HOWS:-nofull nohalf watch}; do for r in ${REPS:-1 2 3}; do
  for w in ${WORLDS:-2_2 2_4 11_1 12_1 12_2 12_3 15_1 15_2 15_4}; do
    s=${w%_*} m=${w#*_} k=0
    for arm in first second label; do
      k=$((k + 1)); name=$out/$how/${arm}_soup${s}_w${m}_r$r
      [[ $how$arm == watchlabel || -e $name.dat ]] ||
        echo "rebalance $arm 0.03 $((190000 + s * 1000 + m * 100 + k * 10 + r)) 40000 0.000244140625 $maps/on_soup${s}_r$m.dat $name $how"
    done
  done; done; done
} | xargs -P "$jobs" -L1 "$bin"
