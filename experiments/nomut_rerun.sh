#!/usr/bin/env bash
# Mutation-off rerun: the 14 clear-winner E014 fights among the new mature soups
# (41 42 50 52 54 55 56), from the SAME start mixes and tags, with
# --mutation_prob 0 and nothing else changed except the random seed (id + 400).
#
# Rule fixed before the runs (2026-12-28): a clear winner holds >= 75% of tagged
# programs at epoch 16,384. <= 4 of 14 clear winners supports "the edge needs
# mutation"; >= 8 refutes it; 5-7 is inconclusive. Runs missing => count reported
# as is, no verdict.
#
# Safe to stop and restart: finished fights are skipped. Gives the GPU up while a
# Steam game runs or while OUT/PAUSE exists (that fight starts again).
#
# Usage: BIN=~/alife/cubff-rr/bin/main experiments/nomut_rerun.sh
#   SEARCH  folders searched for rr_start_seed<id>/0000000000.dat + .tag
set -euo pipefail
BIN=${BIN:?set BIN to the E014 build of bin/main}
OUT=${OUT:-$HOME/alife/runs_nomut}
SEARCH=${SEARCH:-"$HOME/alife/runs_e015/ckpt $HOME/alife/runs/ckpt $HOME/alife/work/run/ckpt"}
IDS=${IDS:-"579 581 586 588 589 591 593 600 578 580 585 587 592 594"}
mkdir -p "$OUT"
exec 9> "$OUT/lock"
flock -n 9 || { echo "already running" >&2; exit 1; }
busy() { [[ -e "$OUT/PAUSE" ]] || pgrep -f 'SteamLaunch AppId=' > /dev/null; }

for id in $IDS; do
  log="$OUT/rr_nomut_seed$((id + 400)).csv"
  [[ -f "$log" ]] && { echo "fight $id: already done"; continue; }
  start=""
  for d in $SEARCH; do
    s="$d/rr_start_seed$id/0000000000"
    if [[ -f "$s.dat" && -f "$s.tag" ]]; then start=$s; break; fi
  done
  if [[ -z "$start" ]]; then echo "fight $id: MISSING start soup, skipped"; continue; fi
  while :; do
    while busy; do sleep 30; done
    t0=$(date +%s)
    "$BIN" --lang bff_noheads --seed $((id + 400)) --max_epochs 16384 \
      --mutation_prob 0 --disable_output --load "$start.dat" \
      --origin_tags "$start.tag" --log "$log.partial" 9>&- &
    pid=$!
    trap 'kill $pid 2>/dev/null || true; exit 1' INT TERM
    stopped=""
    while kill -0 "$pid" 2>/dev/null; do
      if busy; then kill "$pid"; stopped=1; break; fi
      sleep "${POLL:-5}"
    done
    if wait "$pid"; then ok=1; else ok=""; fi
    [[ -n "$stopped" ]] && { echo "fight $id: gave the GPU up, will start again"; continue; }
    [[ -n "$ok" ]] || { echo "fight $id: simulator failed, stopping" >&2; exit 1; }
    mv "$log.partial" "$log"
    echo "$(date '+%F %T') fight $id done in $(( $(date +%s) - t0 )) s"
    break
  done
done
echo "$(date '+%F %T') all fights handled"
