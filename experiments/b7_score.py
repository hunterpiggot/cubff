#!/usr/bin/env python3
"""Mixing scouts: origin shares over time for every finished b7 run.
Usage: b7_score.py [RUN_DIR] [PREFIX=b7_mix_seed]   (needs bin/soup_origin, b7_manifest.csv)
B_TAG=b8 scores round 3 instead (b8_manifest.csv, b8_start_seed, default prefix b8_mix_seed)."""
import csv, glob, os, subprocess, sys
RUN_DIR = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/alife/runs")
TAG = os.environ.get("B_TAG", "b7")
PREFIX = sys.argv[2] if len(sys.argv) > 2 else f"{TAG}_mix_seed"
TOOL = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "bin", "soup_origin")
print("id,group,a,b,frac_a,epoch,only_a,only_b,both,neither")
for r in csv.DictReader(open(os.path.join(RUN_DIR, f"{TAG}_manifest.csv"))):
    soups = sorted(glob.glob(os.path.join(RUN_DIR, "ckpt", f"{PREFIX}{r['id']}", "0*.dat")))
    if not soups:
        continue
    start = os.path.join(RUN_DIR, "ckpt", f"{TAG}_start_seed{r['id']}", "0000000000.dat")
    out = subprocess.run([TOOL, os.path.join(RUN_DIR, r["a"]), os.path.join(RUN_DIR, r["b"]), start] + soups,
                         check=True, capture_output=True, text=True).stdout.splitlines()[1:]
    for line in out:
        f = line.split(",")
        print(",".join([r["id"], r["group"], r["a"].split("/")[1], r["b"].split("/")[1], r["frac_a"]] + f[1:]))
