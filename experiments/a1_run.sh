#!/usr/bin/env bash
# A1 measure check, part 1: run every planted soup through the variety measure
# (one epoch after load, like measure_check.sh) and print measured vs expected.
# Usage (repo root, after a build): experiments/a1_run.sh OUTDIR SOUP.dat...
set -euo pipefail
OUT=$1; shift
BIN=${BIN:-bin/main}
python3 experiments/a1_planted.py "$OUT" "$@"
E=$(python3 - "$1" <<'PY'
import struct,sys
print(struct.unpack("<3Q", open(sys.argv[1],"rb").read(24))[2])
PY
)
printf '%-18s %8s %8s %7s %6s %8s %8s\n' soup expected common count share eff_fam entropy
tail -n +2 "$OUT/expected.csv" | while IFS=, read -r name k shape m j exp; do
  "$BIN" --lang bff_absorb --absorb_stats --seed 1 --load "$OUT/$name.dat" \
    --max_epochs $(( E + 1 )) --print_interval 1 --log "$OUT/$name.csv" \
    --disable_output > /dev/null 2>&1
  python3 - "$OUT/$name.csv" "$name" "$exp" <<'PY'
import csv,sys
r=list(csv.DictReader(open(sys.argv[1])))[-1]
print(f"{sys.argv[2]:<18} {float(sys.argv[3]):8.2f} {float(r['common_families']):8.2f} "
      f"{int(r['common_count']):7d} {float(r['common_share']):6.2f} "
      f"{float(r['eff_families']):8.1f} {float(r['higher_entropy']):8.2f}")
PY
done
