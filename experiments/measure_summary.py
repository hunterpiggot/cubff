#!/usr/bin/env python3
"""Summary table for experiments/measure_check.sh. Usage: measure_summary.py OUT"""
import csv, glob, math, os, statistics, sys

out = sys.argv[1]

def rows(name):
    with open(os.path.join(out, name + ".csv")) as f:
        return list(csv.DictReader(f))

def fams(name):
    res = []
    for line in open(os.path.join(out, name + ".fam")):
        if line.startswith("family_sizes"):
            res.append([int(x) for x in line.split()[1:]])
    return res

def common(sizes, cut):
    total = sum(sizes)
    keep = [n for n in sizes if n >= math.ceil(total * cut)]
    if not keep:
        return 0.0
    t = sum(keep)
    return math.exp(-sum(n / t * math.log(n / t) for n in keep))

def cv(xs):
    m = statistics.mean(xs)
    return statistics.pstdev(xs) / m if m else float("nan")

soups = sorted({int(p.split("_")[-1][:-4]) for p in glob.glob(os.path.join(out, "plateau_*.csv"))})
print("PLATEAU (2,048 epochs, 33 rows): mean and row-to-row CV")
print(f"{'soup':>4} {'entropy':>8} {'eff_fam':>8} {'cv':>5} {'common':>7} {'cv':>5} {'n_common':>8} {'share':>6}  common@0.5% / 1% / 2%")
for s in soups:
    r = rows(f"plateau_{s}")
    ent = [float(x["higher_entropy"]) for x in r]
    eff = [float(x["eff_families"]) for x in r]
    com = [float(x["common_families"]) for x in r]
    nco = [int(x["common_count"]) for x in r]
    sha = [float(x["common_share"]) for x in r]
    f = fams(f"plateau_{s}")
    sens = " / ".join(f"{statistics.mean(common(z, c) for z in f):.2f}" for c in (0.005, 0.01, 0.02))
    print(f"{s:>4} {statistics.mean(ent):8.2f} {statistics.mean(eff):8.1f} {cv(eff):5.2f} "
          f"{statistics.mean(com):7.2f} {cv(com):5.2f} {statistics.mean(nco):8.1f} {statistics.mean(sha):6.2f}  {sens}")
print()
print("KNOWN-ANSWER SOUPS (first row): entropy / eff_families / common_families / common_share")
print(f"{'soup':>4} {'shuffled':>26} {'random':>26} {'mono':>26}")
for s in soups:
    cells = []
    for k in ("shuffled", "random", "mono"):
        x = rows(f"{k}_{s}")[0]
        cells.append(f"{float(x['higher_entropy']):5.2f} {float(x['eff_families']):7.1f} "
                     f"{float(x['common_families']):5.2f} {float(x['common_share']):5.2f}")
    print(f"{s:>4} " + " ".join(f"{c:>26}" for c in cells))
