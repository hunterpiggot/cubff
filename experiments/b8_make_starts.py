#!/usr/bin/env python3
"""Mixing scouts, round 3 (B8): build 50/50 starting soups.

Writes RUN_DIR/ckpt/b8_start_seed<id>/0000000000.dat (+ stub log) and
RUN_DIR/b8_manifest.csv (id,group,a,b,frac_a) for scoring.
  mutation ladder, ids 3R1-3R4 for rate R = 0 (0x), 1 (1/4x), 2 (1/2x),
  3 (2x), 4 (4x): +1, +2 = soup 12 vs 15; +3, +4 = soup 10 vs 11
  top 351-356: soup 2 vs soup 7 (normal rate), six more repeats
Source soups: E010 control repeat 1 at epoch 48,000 (same as B7 pairs).
Run on the coordinator: python3 b8_make_starts.py [RUN_DIR]
"""
import os, random, struct, sys

RUN_DIR = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/alife/runs")
NEW = "ckpt/e010_ctl_r1_seed%d/0000048000.dat"
rows = []
for r, tag in enumerate(("mut0", "mut025", "mut05", "mut2", "mut4")):
    base = 300 + 10 * r
    for k, (a, b) in enumerate([(12, 15), (12, 15), (10, 11), (10, 11)]):
        rows.append((base + 1 + k, tag, NEW % a, NEW % b, 0.5))
for k in range(6):
    rows.append((351 + k, "top", NEW % 2, NEW % 7, 0.5))

def load(rel):
    data = open(os.path.join(RUN_DIR, rel), "rb").read()
    n = struct.unpack("<3Q", data[:24])[1]
    assert len(data) == 24 + 64 * n, rel
    return n, data[24:]

with open(os.path.join(RUN_DIR, "b8_manifest.csv"), "w") as man:
    man.write("id,group,a,b,frac_a\n")
    for rid, group, pa, pb, frac in rows:
        rng = random.Random(f"b8-{rid}")
        n, a = load(pa)
        na = int(round(n * frac))
        progs = [a[64 * k:64 * k + 64] for k in rng.sample(range(n), na)]
        nb, b = load(pb)
        assert nb == n
        progs += [b[64 * k:64 * k + 64] for k in rng.sample(range(n), n - na)]
        rng.shuffle(progs)
        d = os.path.join(RUN_DIR, "ckpt", f"b8_start_seed{rid}")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "0000000000.dat"), "wb") as f:
            f.write(struct.pack("<3Q", 0, n, 1) + b"".join(progs))
        with open(os.path.join(RUN_DIR, f"b8_start_seed{rid}.csv"), "w") as f:
            f.write("epoch,stub,stub,higher_entropy\n1,0,0,9\n")
        man.write(f"{rid},{group},{pa},{pb},{frac}\n")
        print(rid, group, pa, pb, frac)
