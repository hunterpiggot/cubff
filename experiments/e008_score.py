#!/usr/bin/env python3
"""E008 room test: score P1 and P2 by the pre-registered rules.

Usage: python3 experiments/e008_score.py [results/E008]
Writes results/E008/e008_scores.csv (one row per seed) and prints the verdicts.

P1 counted seeds: higher_entropy >= 1.0 at epoch 20,000. Logs have a row every
64 epochs starting at epoch 1 (…, 19969, 20033, …), so the row used is the last
one at or before 20,000 (epoch 19969).
P1 per-seed value: mean over rows with 20,001 <= epoch <= 24,000 of
run_families, minus 1 on rows where empty_run_share >= 0.01 (deviation 3).
P1: median(128)/median(64) >= 1.5 and one-sided Mann-Whitney p < 0.05 ->
supported; ratio < 1.2 -> refuted; else inconclusive (also if < 6 counted).
P2: seeds 1-20, takeover = higher_entropy > 1.0 in any row; one-sided
Cochran-Armitage trend test, scores 0,1,2 for 32,64,128.
"""
import csv, math, statistics, sys, os
from scipy.stats import mannwhitneyu, norm

D = sys.argv[1] if len(sys.argv) > 1 else "results/E008"
SIZES = [32, 64, 128]
rows_out = []
for size in SIZES:
    for seed in range(1, 21):
        path = os.path.join(D, f"e008_{size}_seed{seed}.csv")
        with open(path) as f:
            rs = [{k: float(v) for k, v in r.items()} for r in csv.DictReader(f)]
        first = next((int(r["epoch"]) for r in rs if r["higher_entropy"] > 1.0), None)
        at20k = [r for r in rs if r["epoch"] <= 20000][-1]
        win = [r for r in rs if 20001 <= r["epoch"] <= 24000]
        adj = [r["run_families"] - (1 if r["empty_run_share"] >= 0.01 else 0) for r in win]
        mean = lambda k: statistics.mean(r[k] for r in win)
        rows_out.append(dict(
            size=size, seed=seed, takeover="yes" if first else "no",
            takeover_epoch=first or "", he_at_19969=round(at20k["higher_entropy"], 3),
            he_final=round(rs[-1]["higher_entropy"], 3),
            counted_p1="yes" if at20k["higher_entropy"] >= 1.0 else "no",
            p1_families=round(statistics.mean(adj), 3),
            raw_run_families=round(mean("run_families"), 3),
            top_run_share=round(mean("top_run_share"), 4),
            empty_run_share=round(mean("empty_run_share"), 4),
            ruler_families=round(mean("ruler_families"), 3),
            fixed16_families=round(mean("fixed16_families"), 3),
            window_rows=len(win)))

with open(os.path.join(D, "e008_scores.csv"), "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(rows_out[0]))
    w.writeheader(); w.writerows(rows_out)

def counted(size):
    return [r["p1_families"] for r in rows_out if r["size"] == size and r["counted_p1"] == "yes"]

print("== P1 ==")
for s in SIZES:
    c = counted(s)
    print(f"{s:>3} bytes: counted {len(c)}  median {statistics.median(c) if c else 'n/a'}  values {sorted(c)}")
c64, c128 = counted(64), counted(128)
ratio = statistics.median(c128) / statistics.median(c64)
p = mannwhitneyu(c128, c64, alternative="greater").pvalue
p_less = mannwhitneyu(c128, c64, alternative="less").pvalue
verdict = ("inconclusive (too few seeds)" if min(len(c64), len(c128)) < 6 else
           "supported" if ratio >= 1.5 and p < 0.05 else
           "refuted" if ratio < 1.2 else "inconclusive")
print(f"ratio 128/64 = {ratio:.3f}; one-sided MW p (128>64) = {p:.4f}; (128<64, not pre-registered) p = {p_less:.4f}")
print("P1 verdict:", verdict)
# bootstrap CI for the median ratio
import random
random.seed(8)
bs = sorted(statistics.median(random.choices(c128, k=len(c128))) /
            statistics.median(random.choices(c64, k=len(c64))) for _ in range(10000))
print(f"bootstrap 95% CI for ratio: {bs[250]:.2f} to {bs[9749]:.2f}")

print("== P2 ==")
n = []; x = []
for s in SIZES:
    t = sum(r["takeover"] == "yes" for r in rows_out if r["size"] == s)
    n.append(20); x.append(t)
    # Wilson 95% interval
    ph = t / 20; z = 1.96
    c = (ph + z*z/40) / (1 + z*z/20); h = z*math.sqrt(ph*(1-ph)/20 + z*z/1600) / (1 + z*z/20)
    print(f"{s:>3} bytes: {t}/20 took over ({ph:.0%}, Wilson 95% CI {max(0,c-h):.0%} to {min(1,c+h):.0%})")
sc = [0, 1, 2]; N = sum(n); X = sum(x); pbar = X / N
T = sum(xi * si for xi, si in zip(x, sc)) - pbar * sum(ni * si for ni, si in zip(n, sc))
V = pbar * (1 - pbar) * (sum(ni * si * si for ni, si in zip(n, sc)) - sum(ni * si for ni, si in zip(n, sc)) ** 2 / N)
z = T / math.sqrt(V); p2 = norm.sf(z)
print(f"Cochran-Armitage z = {z:.3f}, one-sided p = {p2:.2e}")
print("P2 verdict:", "supported" if p2 < 0.05 else "refuted" if x[2] <= x[1] else "inconclusive")
