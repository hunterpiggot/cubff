#!/usr/bin/env bash
# B4 drift-scaling SCOUT (no pre-registration, no verdict). Cuts a 2,048-program
# plateau sample down to N programs, runs plain BFF with mutation off, and
# tracks how fast kinds are lost. Under pure drift the chance that two programs
# are different kinds (mirror_het) decays with time constant N / f epochs,
# where f = share of meetings that end in a replacement (E012).
# Usage: experiments/b4_scout.sh SAMPLE.dat OUT_DIR [SIZES="256 512 1024 2048"] [REPS=5]
set -euo pipefail
SRC=$1 OUT=$2 SIZES=${3:-"256 512 1024 2048"} REPS=${4:-5}
mkdir -p "$OUT"
for n in $SIZES; do
  for r in $(seq 1 "$REPS"); do
    d=$OUT/n${n}_r$r
    mkdir -p "$d"
    python3 - "$SRC" "$d/start.dat" "$n" "$r" <<'PY'
import random, struct, sys
src, dst, n, r = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
d = open(src, "rb").read()[24:]
progs = [d[i * 64:(i + 1) * 64] for i in range(len(d) // 64)]
pick = random.Random(1000 * n + r).sample(progs, n)
open(dst, "wb").write(struct.pack("<3Q", 0, n, 1) + b"".join(pick))
PY
    step=$(( n / 8 ))
    bin/main --lang bff_noheads --num "$n" --seed "$r" --load "$d/start.dat" \
      --max_epochs $(( 8 * n + 1 )) --print_interval "$step" --save_interval "$step" \
      --checkpoint_dir "$d" --mutation_prob 0 --disable_output > /dev/null 2>&1
    bin/soup_families "$d"/start.dat "$d"/0*.dat > "$d/families.csv"
    rm "$d"/0*.dat
  done
done
