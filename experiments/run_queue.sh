#!/usr/bin/env bash
# Old entry point, kept so existing commands still work.
# It now adds the experiments to the END of the two-lane queue and makes sure
# the runner is going. See experiments/queue.sh (pilots can jump ahead with
# "queue.sh pilot NAME"). Runner output goes to ~/alife/runs/queue.out.
#
# Usage:   experiments/run_queue.sh e006control e006treatment
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
if (( $# == 0 )); then
  echo "usage: run_queue.sh EXPERIMENT [EXPERIMENT...]   (see experiments/queue.sh)" >&2
  exit 1
fi
# shellcheck disable=SC2068
"$HERE/queue.sh" add $@
"$HERE/queue.sh" start
"$HERE/queue.sh" list
