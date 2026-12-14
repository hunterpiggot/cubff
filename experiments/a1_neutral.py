#!/usr/bin/env python3
"""A1 measure check, part 2: what does the variety measure say for a soup made
by copying and mutation alone, with NO fitness differences between kinds?

Model (no program execution). N programs, each reduced to its running code of
L bytes, all starting as copies of one founder. Every epoch:
  - programs are paired at random; in a share F of pairs one overwrites the
    other (first over second; a broken program cannot copy and is overwritten
    by a working partner)
  - every byte mutates with probability 1/4096; a mutation leaves the program
    working with probability V ("viable share"), otherwise it is broken
All working programs copy equally well, so any variety is drift plus mutation.
At chosen epochs, 2,048 programs are sampled and grouped exactly like
common_families: greedy first fit, a program joins a family when it differs
from the founder in at most L/4 positions; families >= 1% of the sample are
common; score = exp(Shannon) of their shares.

Usage: a1_neutral.py [--n 131072] [--len 20] [--f 0.5] [--v 0.01,0.05,0.2,1]
                     [--epochs 4096,16000,48000] [--reps 1] [--seed 1]
"""
import argparse, math
import numpy as np

ap = argparse.ArgumentParser()
ap.add_argument("--n", type=int, default=131072)
ap.add_argument("--len", type=int, default=20)
ap.add_argument("--f", type=float, default=0.5)
ap.add_argument("--v", default="0.01,0.05,0.2,1")
ap.add_argument("--epochs", default="4096,16000,48000")
ap.add_argument("--reps", type=int, default=1)
ap.add_argument("--seed", type=int, default=1)
a = ap.parse_args()
N, L = a.n, a.len
marks = sorted(int(x) for x in a.epochs.split(","))

def measure(codes, rng):
    s = codes[rng.choice(N, size=min(2048, N), replace=False)]
    limit = L // 4
    founders, sizes = [], []
    for row in s:
        if founders:
            d = (np.asarray(founders) != row).sum(axis=1)
            hit = np.nonzero(d <= limit)[0]
            if hit.size:
                sizes[hit[0]] += 1
                continue
        founders.append(row)
        sizes.append(1)
    sizes = np.array(sizes)
    q = sizes / sizes.sum()
    eff = math.exp(-(q * np.log(q)).sum())
    keep = sizes[sizes >= math.ceil(len(s) / 100)]
    if keep.size == 0:
        return 0.0, 0, 0.0, eff
    qc = keep / keep.sum()
    return math.exp(-(qc * np.log(qc)).sum()), keep.size, keep.sum() / len(s), eff

print("viable  rep  epoch  common  count  share  eff_fam  broken")
for v in (float(x) for x in a.v.split(",")):
    for rep in range(a.reps):
        rng = np.random.default_rng(a.seed * 1000 + rep)
        codes = np.tile(rng.integers(0, 256, L, dtype=np.uint8), (N, 1))
        alive = np.ones(N, bool)
        for epoch in range(1, marks[-1] + 1):
            perm = rng.permutation(N)
            x, y = perm[: N // 2], perm[N // 2:]
            go = rng.random(N // 2) < a.f
            src = np.where(alive[x], x, y)
            dst = np.where(alive[x], y, x)
            ok = go & alive[src]
            codes[dst[ok]] = codes[src[ok]]
            alive[dst[ok]] = True
            m = rng.binomial(N * L, 1 / 4096)
            if m:
                i = rng.integers(0, N, m)
                codes[i, rng.integers(0, L, m)] = rng.integers(0, 256, m)
                alive[i[rng.random(m) >= v]] = False
            if epoch in marks:
                c, k, sh, eff = measure(codes, rng)
                print(f"{v:6.2f} {rep:4d} {epoch:6d} {c:7.2f} {k:6d} {sh:6.2f} "
                      f"{eff:8.1f} {1 - alive.mean():7.3f}", flush=True)
