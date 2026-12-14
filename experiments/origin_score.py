#!/usr/bin/env python3
"""Soup mixing: share of each starting soup over time, from the hidden
origin tags (runs whose starting soup had a .tag, see mix_starts.py).

The simulator logs, every print interval, three tag columns:
  origin_b_bytes  share of all soup bytes whose label is B
  origin_a_progs  share of programs with more than half their bytes A
  origin_b_progs  same for B (the rest are exactly half and half)
This prints them per run at every EVERY-th epoch (default 2,048, the usual
checkpoint spacing) plus the last row.

Usage: origin_score.py RUN_DIR PREFIX [EVERY]
  e.g. origin_score.py ~/alife/runs b8_mix_seed
Output: id,epoch,a_bytes,a_progs,b_progs,split_progs
"""
import csv, glob, os, re, sys

if len(sys.argv) not in (3, 4):
    sys.exit(__doc__)
run_dir, prefix = sys.argv[1], sys.argv[2]
every = int(sys.argv[3]) if len(sys.argv) == 4 else 2048
print("id,epoch,a_bytes,a_progs,b_progs,split_progs")
logs = glob.glob(os.path.join(run_dir, f"{prefix}*.csv"))
key = lambda p: int(re.search(r"(\d+)\.csv$", p).group(1))
for path in sorted((p for p in logs if re.search(rf"{re.escape(prefix)}\d+\.csv$", p)), key=key):
    rows = list(csv.DictReader(open(path)))
    if not rows or "origin_b_bytes" not in rows[0]:
        continue
    for i, r in enumerate(rows):
        e = int(r["epoch"])
        if (e - 1) % every and i != len(rows) - 1:
            continue
        b, ap, bp = float(r["origin_b_bytes"]), float(r["origin_a_progs"]), float(r["origin_b_progs"])
        print(f"{key(path)},{e},{1 - b:.4f},{ap:.4f},{bp:.4f},{1 - ap - bp:.4f}")
