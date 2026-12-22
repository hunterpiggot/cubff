#!/usr/bin/env bash
# E017 scout (leftovers world) at full size: does one mature soup, alone, grow
# the missing kind of copier when using one fuel makes the other?
# Six e010_ctl_r1 epoch-48,000 soups, 4,096 more epochs, two arms with the same
# total fuel (tickets for half the pairs): recycle, and shared as the control.
# MODES="split" adds the third arm: two separate fuels, no recycling.
# Pauses the E016 long haul (OUT/PAUSE) while it runs. Finished runs are
# skipped, so it can be started again after an interruption.
#
# Usage: BIN=.../bin/main experiments/recycle_gpu_scout.sh
set -euo pipefail
SRC_DIR=${SRC_DIR:-$HOME/alife/runs/e010_soups}
RUN_DIR=${RUN_DIR:-$HOME/alife/runs_e017}
LONGHAUL=${LONGHAUL:-$HOME/alife/runs_longhaul}
BIN=${BIN:?set BIN to a GPU build of bin/main}
SOUPS=${SOUPS:-"15 2 12 7 11 10"}
EPOCHS=${EPOCHS:-4096}
MODES=${MODES:-"recycle shared"}
START=48000
mkdir -p "$RUN_DIR"
if [[ -d "$LONGHAUL" ]]; then
  touch "$LONGHAUL/PAUSE"
  trap 'rm -f "$LONGHAUL/PAUSE"' EXIT
  sleep "${SETTLE:-20}"
fi
for s in $SOUPS; do
  for mode in $MODES; do
    name=${mode}_soup$s
    [[ -f "$RUN_DIR/$name.csv" ]] && continue
    t0=$(date +%s)
    "$BIN" --lang bff_recycle --use_fuel "$mode" --seed $(( 1700 + s )) \
      --max_epochs $(( START + EPOCHS )) --disable_output \
      --load "$SRC_DIR/e010_ctl_r1_seed$s/00000$START.dat" \
      --checkpoint_dir "$RUN_DIR/$name" --save_interval 2048 \
      --log "$RUN_DIR/$name.csv.partial"
    mv "$RUN_DIR/$name.csv.partial" "$RUN_DIR/$name.csv"
    echo "$(date '+%F %T') $name $(( $(date +%s) - t0 )) s: $(tail -n 1 "$RUN_DIR/$name.csv")"
  done
done
echo "$(date '+%F %T') E017 scout finished"
