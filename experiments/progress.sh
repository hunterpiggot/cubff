#!/usr/bin/env bash
# Show progress of a seed batch: one line per seed.
#
# Usage:   experiments/progress.sh PREFIX [MAX_EPOCHS]
# Example: experiments/progress.sh bffnoheads_seed
#          experiments/progress.sh e005_long_seed 64000
set -euo pipefail
NAME=${1:?usage: progress.sh PREFIX_OR_QUEUE_NAME [MAX_EPOCHS]}
PREFIX=$NAME
MAX_EPOCHS=${2:-16000}
# A queue name (e.g. e007c_p1_pilot) also works: it is turned into its log
# prefix and its number of epochs.
# shellcheck source=experiments.sh
source "$(cd "$(dirname "$0")" && pwd)/experiments.sh"
if exp_config "$NAME"; then MAX_EPOCHS=${2:-$MAX_EPOCHS}; else PREFIX=$NAME; MAX_EPOCHS=${2:-16000}; fi
RUN_DIR=${RUN_DIR:-$HOME/alife/runs}
THRESHOLD=${THRESHOLD:-1.0}

shopt -s nullglob
files=("$RUN_DIR/${PREFIX}"[0-9]*.csv "$RUN_DIR/${PREFIX}"[0-9]*.csv.partial)
if (( ${#files[@]} == 0 )); then
  echo "no logs found for prefix '$PREFIX' in $RUN_DIR"
  exit 0
fi
printf '%s\n' "${files[@]}" | sort -V | while read -r f; do
  awk -F, -v f="$(basename "$f")" -v thr="$THRESHOLD" -v max="$MAX_EPOCHS" '
    NR > 1 { if ($4 + 0 > thr && !t) t = $1; e = $1; h = $4 }
    END {
      printf "%-34s epoch %6d (%3d%%)  entropy %6.3f  %s\n", f, e, e * 100 / max, h,
        (t ? "crossed " thr " at epoch " t (h + 0 > thr ? "" : ", back below now") : "not yet")
    }' "$f"
done
