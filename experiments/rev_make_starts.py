#!/usr/bin/env python3
"""Reversal mixing scout (Dec 12): build the mixed starting soups.

The reliability census (experiments/reliability_census.cc) gave each saved
E010 control soup a score. Each mix below pairs two epoch-48,000 soups whose
score order is the REVERSE of the Dec 11 mixing order (15 > 2 > 12):
  pair 1: soup 12 repeat 1 (97.96) with soup 15 repeat 3 (97.75)  -> predict 12 wins
  pair 2: soup 12 repeat 1 (97.96) with soup 2  repeat 4 (97.68)  -> predict 12 wins
  pair 3: soup 2  repeat 1 (98.10) with soup 15 repeat 3 (97.75)  -> predict 2 wins
Writes RUN_DIR/ckpt/rev_start_seed<id>/0000000000.dat (+ stub log), id = 10 * pair + repeat,
and RUN_DIR/ckpt/rev_start_seed<id>/sources.txt naming source A and B (for bin/soup_origin).
Run on the coordinator: python3 experiments/rev_make_starts.py [RUN_DIR]
"""
import os, random, struct, sys

RUN_DIR = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/alife/runs")
SRC = "ckpt/e010_ctl_r%d_seed%d/0000048000.dat"
PAIRS = [((1, 12), (3, 15)), ((1, 12), (4, 2)), ((1, 2), (3, 15))]  # (repeat, soup)
REPS = 2

def load(rep, soup):
    path = os.path.join(RUN_DIR, SRC % (rep, soup))
    data = open(path, "rb").read()
    n = struct.unpack("<3Q", data[:24])[1]
    body = data[24:]
    assert len(body) == 64 * n, path
    return path, n, body

for k, (sa, sb) in enumerate(PAIRS, 1):
    (pa, na, a), (pb, nb, b) = load(*sa), load(*sb)
    assert na == nb
    for r in range(1, REPS + 1):
        rid = 10 * k + r
        rng = random.Random(f"rev-{sa}-{sb}-{r}")
        half = na // 2
        progs = [a[64 * i:64 * i + 64] for i in rng.sample(range(na), half)]
        progs += [b[64 * i:64 * i + 64] for i in rng.sample(range(nb), na - half)]
        rng.shuffle(progs)
        d = os.path.join(RUN_DIR, "ckpt", f"rev_start_seed{rid}")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "0000000000.dat"), "wb") as f:
            f.write(struct.pack("<3Q", 0, na, 1) + b"".join(progs))
        with open(os.path.join(d, "sources.txt"), "w") as f:
            f.write(f"A={pa}\nB={pb}\n")
        with open(os.path.join(RUN_DIR, f"rev_start_seed{rid}.csv"), "w") as f:
            f.write("epoch,stub,stub,higher_entropy\n1,0,0,9\n")
        print(f"pair {k} (A = soup {sa[1]} r{sa[0]}, B = soup {sb[1]} r{sb[0]}) repeat {r} -> {d}")
