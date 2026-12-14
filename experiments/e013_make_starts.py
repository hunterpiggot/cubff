#!/usr/bin/env python3
"""E013 drift test: cut the starting soups.

For each plateau soup (E007c, epoch 16,000), each size N and each repeat r,
draws N programs at random without replacement and writes them as a soup the
queue can load:
  RUN_DIR/ckpt/e013_start_n<N>_seed<id>/0000000000.dat
  RUN_DIR/e013_start_n<N>_seed<id>.csv   (stub log so run_seeds.sh accepts it)
where id = 10 * soup + r, so every run also gets its own pairing seed.
Run on the coordinator (where the E007c soups are):
  python3 experiments/e013_make_starts.py [RUN_DIR=~/alife/runs]
"""
import os, random, struct, sys

RUN_DIR = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/alife/runs")
SOUPS = [int(x) for x in os.environ.get("E013_SOUPS", "2 12 15").split()]
SIZES = [int(x) for x in os.environ.get("E013_SIZES", "4096 8192 16384 32768").split()]
REPS = int(os.environ.get("E013_REPS", "3"))
SRC = os.environ.get("E013_SRC", "ckpt/e007c_p1_seed%d/0000016000.dat")

for soup in SOUPS:
    data = open(os.path.join(RUN_DIR, SRC % soup), "rb").read()
    n_all = struct.unpack("<3Q", data[:24])[1]
    body = data[24:]
    assert len(body) == 64 * n_all, "unexpected soup size"
    for n in SIZES:
        for r in range(1, REPS + 1):
            rid = 10 * soup + r
            pick = random.Random(f"e013-{soup}-{n}-{r}").sample(range(n_all), n)
            d = os.path.join(RUN_DIR, "ckpt", f"e013_start_n{n}_seed{rid}")
            os.makedirs(d, exist_ok=True)
            with open(os.path.join(d, "0000000000.dat"), "wb") as f:
                f.write(struct.pack("<3Q", 0, n, 1))
                f.write(b"".join(body[64 * i:64 * i + 64] for i in pick))
            with open(os.path.join(RUN_DIR, f"e013_start_n{n}_seed{rid}.csv"), "w") as f:
                f.write("epoch,stub,stub,higher_entropy\n1,0,0,9\n")
            print(f"soup {soup} N {n} repeat {r} -> {d}")
