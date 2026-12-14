#!/usr/bin/env python3
"""Soup-mixing scout (B6): build the mixed starting soups.

For each pair of plateau soups (E007c, epoch 16,000) and each repeat, takes a
random half of each soup and writes a full-size 50/50 mix the queue can load:
  RUN_DIR/ckpt/b6_start_seed<id>/0000000000.dat  (+ stub log RUN_DIR/b6_start_seed<id>.csv)
id = 10 * pair + repeat; pairs 1 = soups 2+12, 2 = 2+15, 3 = 12+15.
Run on the coordinator: python3 experiments/b6_make_starts.py [RUN_DIR]
"""
import os, random, struct, sys

RUN_DIR = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/alife/runs")
PAIRS = [tuple(int(x) for x in p.split("+")) for p in os.environ.get("B6_PAIRS", "2+12 2+15 12+15").split()]
REPS = int(os.environ.get("B6_REPS", "4"))
SRC = os.environ.get("B6_SRC", "ckpt/e007c_p1_seed%d/0000016000.dat")

def load(soup):
    data = open(os.path.join(RUN_DIR, SRC % soup), "rb").read()
    n = struct.unpack("<3Q", data[:24])[1]
    body = data[24:]
    assert len(body) == 64 * n
    return n, body

for k, (sa, sb) in enumerate(PAIRS, 1):
    (na, a), (nb, b) = load(sa), load(sb)
    assert na == nb
    for r in range(1, REPS + 1):
        rid = 10 * k + r
        rng = random.Random(f"b6-{sa}-{sb}-{r}")
        half = na // 2
        progs = [a[64 * i:64 * i + 64] for i in rng.sample(range(na), half)]
        progs += [b[64 * i:64 * i + 64] for i in rng.sample(range(nb), na - half)]
        rng.shuffle(progs)
        d = os.path.join(RUN_DIR, "ckpt", f"b6_start_seed{rid}")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "0000000000.dat"), "wb") as f:
            f.write(struct.pack("<3Q", 0, na, 1) + b"".join(progs))
        with open(os.path.join(RUN_DIR, f"b6_start_seed{rid}.csv"), "w") as f:
            f.write("epoch,stub,stub,higher_entropy\n1,0,0,9\n")
        print(f"pair {k} (soups {sa}+{sb}) repeat {r} -> {d}")
