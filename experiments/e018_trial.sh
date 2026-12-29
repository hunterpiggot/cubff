#!/usr/bin/env bash
# E018: does checking evolve by itself, and do badges then keep changing?
# Usage: e018_trial.sh BINARY SAMPLE_DIR OUT_DIR [JOBS]
# Plan and scoring rule: https://claude.ai/artifact/QBpziaFzPiLu5hSLP2eAEe
# (fixed 2026-12-28, before this script existed). Score: e018_score.py OUT_DIR
# 5 soups x 4 seeds, '=' on or off, nothing planted. Off runs stop at round
# 20,000, on runs at 200,000. Restartable: finished runs (OUT.dat) are skipped.
set -euo pipefail
bin=$1 samples=$2 out=$3 jobs=${4:-4}
mkdir -p "$out"
job() {  # check soup repeat epochs
  local name=$out/$1_soup$2_r$3
  [[ -e $name.dat ]] || echo "trial $1 0.03 $(( 18000 + $2 * 10 + $3 )) $4 256 0.000244140625 $samples/sample_seed$2.dat $name"
}
{
  for r in 1 2 3 4; do for s in 2 7 11 12 15; do job off $s $r 20000; done; done
  for r in 1 2 3 4; do for s in 2 7 11 12 15; do job on $s $r 200000; done; done
} | xargs -P "$jobs" -L1 "$bin"
