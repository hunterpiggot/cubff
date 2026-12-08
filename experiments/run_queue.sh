#!/usr/bin/env bash
# Run experiments E002 to E005 one after another, 20 seeds each.
# All use the paper's variant (bff_noheads) and differ from the E001 baseline
# in exactly one setting, so each can be compared with E001 directly.
#
# Usage:   nohup experiments/run_queue.sh > ~/alife/runs/queue.out 2>&1 &
#          experiments/run_queue.sh e003 e002      # only these, in this order
#
# Safe to stop and restart: finished seeds are skipped.
# If another soup is already running on this machine, the queue waits for it.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
FIRST=${FIRST:-1}
LAST=${LAST:-20}
export LANG_NAME=bff_noheads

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
    *) echo "unknown experiment '$1' (use e002, e003, e004, e005)" >&2; exit 1 ;;
  esac
}

# Default order: shortest first, so results arrive early.
for exp in "${@:-e003 e002 e005 e004}"; do
  for e in $exp; do
    echo "===== $e starting at $(date '+%Y-%m-%d %H:%M:%S') ====="
    run "$e"
    echo "===== $e finished at $(date '+%Y-%m-%d %H:%M:%S') ====="
  done
done
