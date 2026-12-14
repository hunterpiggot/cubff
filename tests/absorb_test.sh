#!/usr/bin/env bash
# E009 measurement and mechanism check (tests/absorb_test.cc) on the CPU.
# Usage (from the repo root): tests/absorb_test.sh
set -euo pipefail
cd "$(dirname "$0")/.."
CXX=${CXX:-g++}
out=$(mktemp)
$CXX -std=c++17 -O2 -fopenmp -xc++ tests/absorb_test.cc common.cc \
  $(pkg-config --cflags --libs libbrotlienc libbrotlicommon) -o "$out"
status=0
"$out" || status=1
rm -f "$out"
exit $status
