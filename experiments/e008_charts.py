import csv, statistics, math, sys
import matplotlib; matplotlib.use("Agg")
import matplotlib.pyplot as plt
rows = list(csv.DictReader(open(sys.argv[1]))); out = sys.argv[2]
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 11, "axes.spines.top": False,
  "axes.spines.right": False, "axes.edgecolor": "#999", "axes.labelcolor": "#333",
  "xtick.color": "#555", "ytick.color": "#555"})
BLUE, ORANGE, GRAY, TXT = "#257de0", "#f47230", "#c4c4c4", "#191919"
def outcome(r):
    if r["counted_p1"] == "yes": return "held"
    return "collapsed" if r["takeover"] == "yes" else "never"
col = {"held": BLUE, "collapsed": ORANGE, "never": GRAY}
lab = {"held": "Took over and still held at epoch 20,000 (counted for P1)",
       "collapsed": "Took over, then fell back", "never": "Never took over"}
# 1 dot per seed
fig, ax = plt.subplots(figsize=(10, 3.4))
for yi, size in enumerate([128, 64, 32]):
    for r in rows:
        if int(r["size"]) != size: continue
        s = int(r["seed"]); o = outcome(r)
        ax.scatter(s, yi, s=260, color=col[o], edgecolors="white", linewidths=2, zorder=3)
        ax.text(s, yi, str(s), ha="center", va="center", fontsize=7.5,
                color="white" if o != "never" else "#555", zorder=4)
ax.set_yticks([0, 1, 2], ["128 bytes", "64 bytes", "32 bytes"]); ax.set_xticks([])
ax.set_xlim(0.3, 20.7); ax.set_ylim(-0.6, 2.6); ax.spines["bottom"].set_visible(False); ax.spines["left"].set_visible(False)
ax.tick_params(left=False)
for o in ["held", "collapsed", "never"]: ax.scatter([], [], s=90, color=col[o], label=lab[o])
ax.legend(loc="upper center", bbox_to_anchor=(0.5, -0.02), ncol=3, frameon=False, fontsize=9)
ax.set_title("E008: what happened to each seed (number = seed)", loc="left", color=TXT, fontsize=12)
fig.tight_layout(); fig.savefig(f"{out}/e008_seed_outcomes.png", dpi=200); plt.close(fig)
# 2 takeover rate
fig, ax = plt.subplots(figsize=(6, 4))
sizes = [32, 64, 128]; rates = []; los = []; his = []
for s in sizes:
    t = sum(r["takeover"] == "yes" for r in rows if int(r["size"]) == s); p = t / 20; z = 1.96
    c = (p + z*z/40) / (1 + z*z/20); h = z*math.sqrt(p*(1-p)/20 + z*z/1600) / (1 + z*z/20)
    rates.append(p*100); los.append(p*100 - max(0, c-h)*100); his.append(min(1, c+h)*100 - p*100)
    ax.text(sizes.index(s), p*100 + his[-1] + 3, f"{t}/20", ha="center", color=TXT, fontsize=11)
ax.bar(range(3), rates, color=BLUE, width=0.55, zorder=2)
ax.errorbar(range(3), rates, yerr=[los, his], fmt="none", ecolor="#555", capsize=5, lw=1.2, zorder=3)
ax.set_xticks(range(3), ["32 bytes", "64 bytes", "128 bytes"]); ax.set_ylim(0, 118); ax.set_yticks([0, 25, 50, 75, 100])
ax.set_ylabel("Seeds that took over (%)"); ax.yaxis.grid(True, color="#eee", zorder=0)
ax.set_title("Takeover rate by program length\n(whiskers: 95% interval)", loc="left", color=TXT, fontsize=12)
fig.tight_layout(); fig.savefig(f"{out}/e008_takeover_rate.png", dpi=200); plt.close(fig)
# 3 box plot
fig, ax = plt.subplots(figsize=(6.5, 4.6))
data = [[float(r["p1_families"]) for r in rows if int(r["size"]) == s and r["counted_p1"] == "yes"] for s in (64, 128)]
m64 = statistics.median(data[0])
ax.boxplot(data, positions=[0, 1], widths=0.45, showfliers=False, medianprops=dict(color=TXT, lw=2),
           boxprops=dict(color="#777"), whiskerprops=dict(color="#777"), capprops=dict(color="#777"))
import random; random.seed(1)
for i, d in enumerate(data):
    ax.scatter([i + random.uniform(-0.13, 0.13) for _ in d], d, s=40, color=BLUE, edgecolors="white", lw=1, zorder=3)
ax.axhline(1.5*m64, color=ORANGE, lw=2, ls="--"); ax.text(1.42, 1.5*m64, f"target for 128:\n1.5 × 64-byte median = {1.5*m64:.1f}", va="bottom", fontsize=9, color=ORANGE)
ax.axhline(1.2*m64, color="#999", lw=1.2, ls=":"); ax.text(1.42, 1.2*m64, f"refuted below\n1.2 × = {1.2*m64:.1f}", va="bottom", fontsize=9, color="#666")
for i, d in enumerate(data):
    ax.text(i, -2.6, f"median {statistics.median(d):.1f}  (n={len(d)})", ha="center", fontsize=9, color=TXT)
ax.set_xticks([0, 1], ["64 bytes (control)", "128 bytes"]); ax.set_xlim(-0.5, 2.3); ax.set_ylim(-4, 25)
ax.set_ylabel("Running-code families\n(mean, epochs 20,001-24,000)")
ax.set_title("P1: families per counted seed vs the target", loc="left", color=TXT, fontsize=12)
ax.yaxis.grid(True, color="#eee", zorder=0)
fig.tight_layout(); fig.savefig(f"{out}/e008_families_boxplot.png", dpi=200); plt.close(fig)
