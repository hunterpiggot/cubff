#!/usr/bin/env python3
"""Mixing scouts, round 2 (B7): build mixed starting soups from a table.

Writes RUN_DIR/ckpt/b7_start_seed<id>/0000000000.dat (+ stub log) and
RUN_DIR/b7_manifest.csv (id,group,a,b,frac_a) for scoring.
  invade 101-106: 16k soups, soup A at 10% or 90% (pairs 2/12, 12/15, 2/15)
  time   111-116: soup S at epoch 16,000 (A) vs the same soup's E010 control
                  repeat 1 at epoch 48,000 (B), S = 2, 12, 15, two repeats
  pairs  201-230: all 15 pairs of the six E010 control soups at epoch 48,000,
                  50/50, two repeats
Run on the coordinator: python3 b7_make_starts.py [RUN_DIR]
"""
import itertools, os, random, struct, sys

RUN_DIR = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/alife/runs")
OLD = "ckpt/e007c_p1_seed%d/0000016000.dat"
NEW = "ckpt/e010_ctl_r1_seed%d/0000048000.dat"
rows = []
i = 101
for a, b in [(2, 12), (12, 15), (2, 15)]:
    for frac in (0.1, 0.9):
        rows.append((i, "invade", OLD % a, OLD % b, frac)); i += 1
i = 111
for s in (2, 12, 15):
    for _ in range(2):
        rows.append((i, "time", OLD % s, NEW % s, 0.5)); i += 1
i = 201
for a, b in itertools.combinations((2, 7, 10, 11, 12, 15), 2):
    for _ in range(2):
        rows.append((i, "pairs", NEW % a, NEW % b, 0.5)); i += 1
if os.environ.get("B7_ONLY"):
    keep = {int(x) for x in os.environ["B7_ONLY"].split()}
    rows = [r for r in rows if r[0] in keep]

cache = {}
def load(rel):
    if rel not in cache:
        data = open(os.path.join(RUN_DIR, rel), "rb").read()
        n = struct.unpack("<3Q", data[:24])[1]
        assert len(data) == 24 + 64 * n, rel
        cache.clear()  # keep memory low: one soup at a time is enough
        cache[rel] = (n, data[24:])
    return cache[rel]

with open(os.path.join(RUN_DIR, "b7_manifest.csv"), "w") as man:
    man.write("id,group,a,b,frac_a\n")
    for rid, group, pa, pb, frac in rows:
        rng = random.Random(f"b7-{rid}")
        n, a = load(pa)
        na = int(round(n * frac))
        progs = [a[64 * k:64 * k + 64] for k in rng.sample(range(n), na)]
        nb, b = load(pb)
        assert nb == n
        progs += [b[64 * k:64 * k + 64] for k in rng.sample(range(n), n - na)]
        rng.shuffle(progs)
        d = os.path.join(RUN_DIR, "ckpt", f"b7_start_seed{rid}")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "0000000000.dat"), "wb") as f:
            f.write(struct.pack("<3Q", 0, n, 1) + b"".join(progs))
        with open(os.path.join(RUN_DIR, f"b7_start_seed{rid}.csv"), "w") as f:
            f.write("epoch,stub,stub,higher_entropy\n1,0,0,9\n")
        man.write(f"{rid},{group},{pa},{pb},{frac}\n")
        print(rid, group, pa, pb, frac)
