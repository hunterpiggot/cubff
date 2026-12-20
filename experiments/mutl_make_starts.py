#!/usr/bin/env python3
"""Mutation-rate ladder scout (Dec 19): build the mixed starting soups.

Reversal-scout pair 1 (soup 12 repeat 1 vs soup 15 repeat 3, both at epoch
48,000; soup 15 won both rev_mix repeats) rerun at five mutation rates.
Each repeat r uses ONE 50/50 start soup for every rate (the same cut as
rev_make_starts.py, so repeats 1 and 2 match rev_mix seeds 11 and 12), so the
only thing that changes along a ladder is the mutation rate.
Run id = 10 * rate_index + repeat, rate_index 1..5 = 0, 0.5x, 1x, 2x, 4x.
Writes SRC_DIR-based starts into RUN_DIR/ckpt/mutl_start_seed<id>/0000000000.dat
(+ sources.txt for bin/soup_origin, + stub log).
Usage: python3 experiments/mutl_make_starts.py SRC_DIR RUN_DIR [REPS]
"""
import os, random, struct, sys

SRC_DIR, RUN_DIR = sys.argv[1], sys.argv[2]
REPS = int(sys.argv[3]) if len(sys.argv) > 3 else 3
SRC = "e010_ctl_r%d_seed%d/0000048000.dat"
SA, SB = (1, 12), (3, 15)  # (repeat, soup)

def load(rep, soup):
    path = os.path.join(SRC_DIR, SRC % (rep, soup))
    data = open(path, "rb").read()
    n = struct.unpack("<3Q", data[:24])[1]
    body = data[24:]
    assert len(body) == 64 * n, path
    return path, n, body

(pa, na, a), (pb, nb, b) = load(*SA), load(*SB)
assert na == nb
for r in range(1, REPS + 1):
    rng = random.Random(f"rev-{SA}-{SB}-{r}")
    half = na // 2
    progs = [a[64 * i:64 * i + 64] for i in rng.sample(range(na), half)]
    progs += [b[64 * i:64 * i + 64] for i in rng.sample(range(nb), na - half)]
    rng.shuffle(progs)
    soup = struct.pack("<3Q", 0, na, 1) + b"".join(progs)
    for k in range(1, 6):
        rid = 10 * k + r
        d = os.path.join(RUN_DIR, "ckpt", f"mutl_start_seed{rid}")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "0000000000.dat"), "wb") as f:
            f.write(soup)
        with open(os.path.join(d, "sources.txt"), "w") as f:
            f.write(f"A={pa}\nB={pb}\n")
        with open(os.path.join(RUN_DIR, f"mutl_start_seed{rid}.csv"), "w") as f:
            f.write("epoch,stub,stub,higher_entropy\n1,0,0,9\n")
    print(f"repeat {r}: start soup written for ids {', '.join(str(10*k+r) for k in range(1,6))}")
