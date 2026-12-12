#!/usr/bin/env python3
"""B4 scout summary. Usage: b4_scout_summary.py OUT_DIR [f]
Per soup size: epochs until one kind is left (mirror_het < 0.05) in each repeat,
and the decay time of the mean mirror_het (fit of log het against epoch while
the mean is above 0.1). Pure drift predicts decay time = N / f."""
import csv, glob, math, os, statistics, sys
out = sys.argv[1]
f = float(sys.argv[2]) if len(sys.argv) > 2 else None
sizes = sorted({int(os.path.basename(p).split("_")[0][1:]) for p in glob.glob(out + "/n*_r*")})
print("N      one kind left at epoch (each repeat; - = not by 8N)   median/N  decay_time  decay/N" + ("  drift N/f" if f else ""))
for n in sizes:
    fix, series = [], []
    for d in sorted(glob.glob(f"{out}/n{n}_r*")):
        if not os.path.exists(d + "/families.csv"):
            continue
        rows = list(csv.DictReader(open(d + "/families.csv")))
        ts = [(int(r["epoch"]) - 1, float(r["mirror_het"])) for r in rows]
        series.append(ts)
        hit = [t for t, h in ts if h < 0.05]
        fix.append(hit[0] if hit else None)
    if not series:
        continue
    m = min(len(s) for s in series)
    mean = [(series[0][i][0], statistics.mean(s[i][1] for s in series)) for i in range(m)]
    pts = [(t, math.log(h)) for t, h in mean if h > 0.1]
    tau = float("nan")
    if len(pts) >= 3:
        mt = statistics.mean(t for t, _ in pts); ml = statistics.mean(l for _, l in pts)
        slope = sum((t - mt) * (l - ml) for t, l in pts) / sum((t - mt) ** 2 for t, _ in pts)
        tau = -1 / slope if slope < 0 else float("inf")
    med = statistics.median(x if x is not None else 8 * n for x in fix)
    print(f"{n:<6} {' '.join(str(x) if x is not None else '-' for x in fix):<52} {med / n:8.2f} {tau:10.0f} {tau / n:8.2f}" + (f" {n / f:10.0f}" if f else ""))
