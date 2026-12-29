#!/usr/bin/env bash
# Checker test (scout): can a hand-planted copier that checks its neighbour's
# badge spread from 1% in the finished neighbour-copy maps?
# Usage: checker_test.sh BINARY MAP_DIR OUT_DIR [EPOCHS] [JOBS]
# MAP_DIR: output of neighbour_copy_scout.sh.
#
# Rule fixed before the runs (2026-12-28): at death 0.03, soup by soup, checkers
# win if their line has more living copiers than the twins' line after the last
# round in at least 2 of 3 repeats (WHO both, CHECK on). Checkers must win in at
# least 4 of 5 soups, or the idea is dropped. Everything else is context:
#   both off      '=' does nothing: how far chance alone moves two equal lines
#   checker, twin planted alone
#   death 0.01, 0.1
set -euo pipefail
bin=$1 maps=$2 out=$3 epochs=${4:-20000} jobs=${5:-4}
mkdir -p "$out"
job() {  # who check death soup repeat
  local name=$out/$1_$2_d$3_soup$4_r$5
  [[ -e $name.line ]] || echo "plant $1 $2 $3 $(( $4 * 10 + $5 )) $epochs 0.000244140625 $maps/other_map_d$3_soup$4.dat $name"
}
{
  for r in 1 2 3; do for s in 2 7 11 12 15; do job both on 0.03 $s $r; done; done
  for s in 2 7 11 12 15; do job both off 0.03 $s 1; done
  for s in 2 7 11 12 15; do job checker on 0.03 $s 1; job twin on 0.03 $s 1; done
  for s in 2 7 11 12 15; do job both on 0.01 $s 1; job both on 0.1 $s 1; done
} | xargs -P "$jobs" -L1 "$bin"
