#!/usr/bin/env bash
# Run the named experiments one after another.
#
# Usage:   nohup experiments/run_queue.sh e006control e006treatment \
#              > ~/alife/runs/queue.out 2>&1 &
#
# Safe to stop and restart: finished seeds are skipped.
# If another soup is already running on this machine, the queue waits for it.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
FIRST=${FIRST:-1}
LAST=${LAST:-20}
export LANG_NAME=${LANG_NAME:-bff_noheads}

while pgrep -f "run_seeds.sh" > /dev/null || pgrep -f "bin/main --lang" > /dev/null; do
  echo "another soup is running, waiting... ($(date '+%H:%M'))"
  sleep 60
done

run() {
  case "$1" in
    e003) # smaller soup: 2^15 programs instead of 2^17
      PREFIX=e003_n15_seed EXTRA_ARGS="--num 32768" "$HERE/run_seeds.sh" "$FIRST" "$LAST" ;;
    e002) # no random mutation at all
      PREFIX=e002_nomut_seed EXTRA_ARGS="--mutation_prob 0" "$HERE/run_seeds.sh" "$FIRST" "$LAST" ;;
    e005) # four times longer: 64,000 epochs instead of 16,000
      PREFIX=e005_long_seed MAX_EPOCHS=64000 "$HERE/run_seeds.sh" "$FIRST" "$LAST" ;;
    e004) # larger soup: 2^19 programs instead of 2^17
      PREFIX=e004_n19_seed EXTRA_ARGS="--num 524288" "$HERE/run_seeds.sh" "$FIRST" "$LAST" ;;
    e006pilot) # E006 pilot: treatment settings, seeds 101-105, judged on takeover only
      LANG_NAME=bff_fuel PREFIX=e006_pilot_seed \
        EXTRA_ARGS="--fuel_mode split --fuel_push ${E006_SPLIT:-0.25} --fuel_pull ${E006_SPLIT:-0.25}" \
        "$HERE/run_seeds.sh" 101 105 ;;
    e006control) # E006 control: one shared fuel
      LANG_NAME=bff_fuel PREFIX=e006_control_seed \
        EXTRA_ARGS="--fuel_mode shared --fuel_push ${E006_SHARED:-0.5}" \
        "$HERE/run_seeds.sh" "$FIRST" "$LAST" ;;
    e006treatment) # E006 treatment: push fuel and pull fuel
      LANG_NAME=bff_fuel PREFIX=e006_treatment_seed \
        EXTRA_ARGS="--fuel_mode split --fuel_push ${E006_SPLIT:-0.25} --fuel_pull ${E006_SPLIT:-0.25}" \
        "$HERE/run_seeds.sh" "$FIRST" "$LAST" ;;
    e007pilot) # E007 pilot: strict arm, seeds 101-105, judged on takeover only
      LANG_NAME=bff_lock${E007_STRICT:-2} PREFIX=e007_pilot_seed EXTRA_ARGS="--lock_stats" \
        "$HERE/run_seeds.sh" 101 105 ;;
    e007control) # E007 control: the lock never blocks
      LANG_NAME=bff_lock8 PREFIX=e007_control_seed EXTRA_ARGS="--lock_stats" \
        "$HERE/run_seeds.sh" "$FIRST" "$LAST" ;;
    e007loose) # E007 loose arm: key fits when 4 or fewer bits differ
      LANG_NAME=bff_lock4 PREFIX=e007_loose_seed EXTRA_ARGS="--lock_stats" \
        "$HERE/run_seeds.sh" "$FIRST" "$LAST" ;;
    e007strict) # E007 strict arm: key fits when 2 (or E007_STRICT) or fewer bits differ
      LANG_NAME=bff_lock${E007_STRICT:-2} PREFIX=e007_strict_seed EXTRA_ARGS="--lock_stats" \
        "$HERE/run_seeds.sh" "$FIRST" "$LAST" ;;
    *) echo "unknown experiment '$1' (use e002, e003, e004, e005, e006pilot, e006control, e006treatment, e007pilot, e007control, e007loose, e007strict)" >&2; exit 1 ;;
  esac
}

if (( $# == 0 )); then
  echo "usage: run_queue.sh EXPERIMENT [EXPERIMENT...]" >&2
  echo "  e006pilot e006control e006treatment   (E006: two fuels)" >&2
  echo "  e007pilot e007control e007loose e007strict   (E007: lock and key)" >&2
  echo "  e003 e002 e005 e004                   (parked settings-only runs)" >&2
  exit 1
fi
for exp in "$@"; do
  for e in $exp; do
    echo "===== $e starting at $(date '+%Y-%m-%d %H:%M:%S') ====="
    run "$e"
    echo "===== $e finished at $(date '+%Y-%m-%d %H:%M:%S') ====="
  done
done
