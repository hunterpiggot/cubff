#!/usr/bin/env bash
# E008 measurement check: runs tests/fingerprint_test.cc at 32, 64 and 128
# bytes on the CPU. Usage (from the repo root): tests/fingerprint_test.sh
set -euo pipefail
cd "$(dirname "$0")/.."
CXX=${CXX:-g++}
status=0
for t in 32 64 128; do
  out=$(mktemp)
  $CXX -std=c++17 -O2 -fopenmp -DCUBFF_TAPE_SIZE=$t -xc++ tests/fingerprint_test.cc \
    common.cc $(pkg-config --cflags --libs libbrotlienc libbrotlicommon) -o "$out"
  "$out" || status=1
  rm -f "$out"
  echo
done
exit $status
