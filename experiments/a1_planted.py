#!/usr/bin/env python3
"""A1 measure check, part 1: soups with a KNOWN number of kinds.

Usage: a1_planted.py OUTDIR SOUP.dat [SOUP.dat ...]
Each SOUP.dat is a saved plateau soup from a different seed (3 x size_t header,
then 64-byte programs). The most common program of each soup is one "kind".
Writes OUTDIR/k{K}_{shares}_m{M}_j{J}.dat for K = 1..len(soups):
  shares  eq  = equal shares, sk = skewed (each kind half the one before)
  M       mean number of random byte changes per program (Poisson), a stand-in
          for the mutation cloud around a kind
  J       percent of slots filled with random programs (junk)
and OUTDIR/expected.csv with the known answer exp(Shannon) of the planted
shares. Program order is shuffled, so the measure's stride sample is random.
"""
import collections, csv, math, os, struct, sys
import numpy as np

out, srcs = sys.argv[1], sys.argv[2:]
os.makedirs(out, exist_ok=True)
rng = np.random.default_rng(12345)
kinds, header, n = [], None, None
for s in srcs:
    data = open(s, "rb").read()
    header = data[:24]
    _, n, _ = struct.unpack("<3Q", header)
    soup = data[24:]
    top, c = collections.Counter(
        soup[i * 64:(i + 1) * 64] for i in range(n)).most_common(1)[0]
    kinds.append(np.frombuffer(top, dtype=np.uint8))
    print(f"{s}: top program x{c}", file=sys.stderr)

rows = []
for k in range(1, len(kinds) + 1):
    for shape in ("eq", "sk"):
        if shape == "sk" and k == 1:
            continue
        w = np.ones(k) if shape == "eq" else 0.5 ** np.arange(k)
        w = w / w.sum()
        expected = math.exp(-sum(x * math.log(x) for x in w))
        for m in (0, 1, 3):
            for j in (0, 10):
                label = rng.choice(k, size=n, p=w)
                soup = np.stack(kinds)[label].copy()
                nmut = rng.poisson(m, size=n) if m else np.zeros(n, int)
                for t in range(nmut.max() if m else 0):
                    idx = np.nonzero(nmut > t)[0]
                    soup[idx, rng.integers(0, 64, idx.size)] = rng.integers(
                        0, 256, idx.size)
                junk = rng.random(n) < j / 100
                soup[junk] = rng.integers(0, 256, (int(junk.sum()), 64))
                name = f"k{k}_{shape}_m{m}_j{j}"
                open(os.path.join(out, name + ".dat"), "wb").write(
                    header + soup.astype(np.uint8).tobytes())
                rows.append((name, k, shape, m, j, f"{expected:.3f}"))
with open(os.path.join(out, "expected.csv"), "w", newline="") as f:
    cw = csv.writer(f)
    cw.writerow(["name", "k", "shares", "mut_per_program", "junk_pct", "expected"])
    cw.writerows(rows)
print(f"wrote {len(rows)} soups to {out}", file=sys.stderr)
