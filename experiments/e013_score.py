#!/usr/bin/env python3
"""E013 drift test: score.  Usage: e013_score.py [RUN_DIR=~/alife/runs]

Needs bin/soup_families and the saved soups in RUN_DIR/ckpt/e013_*.
Kind diversity = mirror_het (chance that two sampled programs are different
kinds, fixed counter). For each size N the mirror_het curves of all runs are
averaged, each first divided by its own starting value. Decay time tau =
area under that mean curve up to 4N epochs (for an exponential, area = tau).
Pure drift predicts tau = N / f, f = share of meetings ending in replacement.
Rule (pre-registered): SUPPORTED if tau/N is between 0.5 and 2.0 at every
size AND the slope of log tau against log N is between 0.7 and 1.3.
REFUTED if the slope is below 0.5 or above 1.5, or tau/N is outside 0.25-4
at any size. Otherwise INCONCLUSIVE.
"""
import csv, glob, io, math, os, re, statistics, subprocess, sys

RUN_DIR = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/alife/runs")
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOL = os.path.join(HERE, "bin", "soup_families")
CACHE = os.path.join(RUN_DIR, "e013_families")
os.makedirs(CACHE, exist_ok=True)

runs = {}
for d in sorted(glob.glob(os.path.join(RUN_DIR, "ckpt", "e013_n*_seed*"))):
    m = re.search(r"e013_n(\d+)_seed(\d+)$", d)
    n, rid = int(m.group(1)), int(m.group(2))
    out = os.path.join(CACHE, os.path.basename(d) + ".csv")
    soups = sorted(glob.glob(d + "/0*.dat"))
    start = os.path.join(RUN_DIR, "ckpt", f"e013_start_n{n}_seed{rid}", "0000000000.dat")
    if len(soups) < 16:
        print(f"skip {os.path.basename(d)}: {len(soups)} of 16 soups saved", file=sys.stderr)
        continue
    if not os.path.exists(out):
        txt = subprocess.run([TOOL, start] + soups, check=True, capture_output=True, text=True).stdout
        open(out, "w").write(txt)
    rows = list(csv.DictReader(open(out)))
    ts = [(max(int(r["epoch"]) - 1, 0), float(r["mirror_het"])) for r in rows]
    runs.setdefault(n, []).append((rid, ts))

print("Per run: epochs until one kind is left (mirror_het < 0.05), '-' = not by 4N")
print(f"{'N':>6} {'soup':>4} {'rep':>3} {'het0':>6} {'het@N':>6} {'het@2N':>6} {'het@4N':>6} {'one kind at':>11} {'/N':>5}")
taus = {}
for n in sorted(runs):
    norm = []
    for rid, ts in sorted(runs[n]):
        h0 = ts[0][1]
        at = dict(ts)
        hit = [t for t, h in ts if h < 0.05]
        fx = hit[0] if hit else None
        print(f"{n:>6} {rid // 10:>4} {rid % 10:>3} {h0:6.3f} {at.get(n, float('nan')):6.3f} "
              f"{at.get(2 * n, float('nan')):6.3f} {at.get(4 * n, float('nan')):6.3f} "
              f"{fx if fx is not None else '-':>11} {(fx / n if fx is not None else float('nan')):5.2f}")
        if h0 > 0.05:
            norm.append([(t, h / h0) for t, h in ts])
    if not norm:
        continue
    m = min(len(s) for s in norm)
    mean = [(norm[0][i][0], statistics.mean(s[i][1] for s in norm)) for i in range(m)]
    area = sum((mean[i + 1][0] - mean[i][0]) * (mean[i][1] + mean[i + 1][1]) / 2 for i in range(m - 1))
    taus[n] = (area, len(norm), mean[-1][1])

print()
print(f"{'N':>6} {'runs':>4} {'tau (epochs)':>12} {'tau/N':>6} {'mean het left at 4N':>20}")
for n, (tau, k, left) in sorted(taus.items()):
    print(f"{n:>6} {k:>4} {tau:12.0f} {tau / n:6.2f} {left:20.3f}")
if len(taus) >= 3:
    xs = [math.log(n) for n in sorted(taus)]
    ys = [math.log(taus[n][0]) for n in sorted(taus)]
    mx, my = statistics.mean(xs), statistics.mean(ys)
    slope = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / sum((x - mx) ** 2 for x in xs)
    ratios = [taus[n][0] / n for n in taus]
    print(f"\nslope of log tau against log N = {slope:.2f}   (drift predicts 1.0)")
    if all(0.5 <= r <= 2.0 for r in ratios) and 0.7 <= slope <= 1.3:
        v = "SUPPORTED"
    elif slope < 0.5 or slope > 1.5 or any(r < 0.25 or r > 4 for r in ratios):
        v = "REFUTED"
    else:
        v = "INCONCLUSIVE"
    print("Verdict by the pre-registered rule:", v)
else:
    print("\nFewer than 3 sizes finished: no verdict yet.")
