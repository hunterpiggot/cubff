#!/usr/bin/env bash
# E016 long haul: do plain BFF soups keep getting better, or level off?
# Continues six mature soups (e010_ctl_r1, epoch 48,000, seeds 2 7 10 11 12 15)
# to epoch 262,144 with stock bff_noheads and default settings.
#
# The soup is saved every STEP epochs and always resumes from its newest save,
# so the script can be stopped (or the PC switched off) at any time and started
# again; at most one step (~17 min on the RTX 3060) is lost. The least advanced
# soup always goes next, so all six stay at about the same age.
#
# Gives the GPU up while a Steam game runs, or while OUT/PAUSE exists.
#
# Usage: SRC_DIR=~/alife/runs/e010_soups OUT=~/alife/runs_longhaul \
#          BIN=.../bin/main experiments/longhaul_run.sh
set -euo pipefail
SRC_DIR=${SRC_DIR:-$HOME/alife/runs/e010_soups}
OUT=${OUT:-$HOME/alife/runs_longhaul}
BIN=${BIN:?set BIN to a GPU build of bin/main}
SOUPS=${SOUPS:-"2 7 10 11 12 15"}
START=${START:-48000}
END=${END:-262144}
STEP=${STEP:-8192}   # must be a multiple of 64
SEED_BASE=${SEED_BASE:-1600}

mkdir -p "$OUT"
# File descriptor 9 holds a lock so that two copies can never run together.
exec 9> "$OUT/lock"
flock -n 9 || { echo "already running" >&2; exit 1; }

busy() { [[ -e "$OUT/PAUSE" ]] || pgrep -f 'SteamLaunch AppId=' > /dev/null; }
newest() {  # newest complete save of soup $1 (a killed run can leave a short one)
  local f n
  for f in $(ls -r "$OUT/soup$1"/*.dat); do
    n=$(od -An -tu8 -j8 -N8 "$f" | tr -d ' ')
    if [[ -n "$n" && $(stat -c %s "$f") -eq $(( 24 + 64 * n )) ]]; then
      echo "$f"; return
    fi
  done
}

for s in $SOUPS; do
  first=$(printf '%s/soup%s/%010d.dat' "$OUT" "$s" "$START")
  if [[ ! -f "$first" ]]; then
    mkdir -p "$OUT/soup$s"
    cp "$SRC_DIR/e010_ctl_r1_seed$s/$(printf '%010d' "$START").dat" "$first.tmp"
    mv "$first.tmp" "$first"
  fi
done

while :; do
  best=""; best_epoch=$END
  for s in $SOUPS; do
    f=$(newest "$s"); e=$(basename "$f" .dat); e=$((10#$e))
    if (( e < best_epoch )); then best=$s; best_epoch=$e; best_file=$f; fi
  done
  [[ -n "$best" ]] || break
  if busy; then sleep 30; continue; fi
  next=$(( (best_epoch / STEP + 1) * STEP ))
  (( next <= END )) || next=$END
  log="$OUT/soup$best/log_$(printf '%010d' "$best_epoch").csv"
  t0=$(date +%s)
  "$BIN" --lang bff_noheads --seed $(( SEED_BASE + best )) --max_epochs "$next" \
    --disable_output --load "$best_file" --log "$log.partial" \
    --checkpoint_dir "$OUT/soup$best" --save_interval "$STEP" 9>&- &
  pid=$!
  trap 'kill $pid 2>/dev/null || true; exit 1' INT TERM
  stopped=""
  while kill -0 "$pid" 2>/dev/null; do
    if busy; then kill "$pid"; stopped=1; break; fi
    sleep "${POLL:-5}"
  done
  if wait "$pid"; then ok=1; else ok=""; fi
  if [[ -n "$stopped" ]]; then
    echo "$(date '+%F %T') soup $best: gave the GPU up, will redo from $best_epoch"
  elif [[ -n "$ok" ]]; then
    mv "$log.partial" "$log"
    echo "$(date '+%F %T') soup $best: $best_epoch -> $next in $(( $(date +%s) - t0 )) s, entropy $(tail -n 1 "$log" | cut -d, -f4)"
  else
    echo "$(date '+%F %T') soup $best: simulator failed, stopping" >&2
    exit 1
  fi
done
echo "$(date '+%F %T') long haul finished"
