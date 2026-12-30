#!/usr/bin/env bash
# E023: E019 (watch: freeloaders copied) and E021 (inert: never copied) again, on
# worlds grown from starting soups not used before.
# Usage: e023_repeat.sh BINARY NEW_WORLDS_DIR OUT_DIR [JOBS]
# Worlds: e023_select.py. Rule: e023_score.py. Restartable.
set -euo pipefail
bin=$1 maps=$2 out=$3 jobs=${4:-4}
mkdir -p "$out"/{watch,inert}
worlds=${WORLDS:-$(python3 -B "$(dirname "$0")/e023_select.py" "$maps")}
{
  for r in ${REPS:-1 2 3}; do for w in $worlds; do for how in watch inert; do
    s=${w%_*} m=${w#*_} k=0
    for arm in first second label; do
      k=$((k + 1)); name=$out/$how/${arm}_soup${s}_w${m}_r$r
      [[ -e $name.dat ]] || echo "rebalance $arm 0.03 $((190000 + s * 1000 + m * 100 + k * 10 + r)) 40000 0.000244140625 $maps/on_soup${s}_r$m.dat $name $how"
    done
  done; done; done
} | xargs -P "$jobs" -L1 "$bin"
