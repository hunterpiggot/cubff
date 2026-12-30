#!/usr/bin/env python3
"""Scores E023: do E019 and E021 repeat in new soups? Usage: e023_score.py OUT_DIR | test

Rule, fixed 2026-12-30 before any new world was finished. Share, a climbing run, a
lost run and a climbing world are exactly as in e021_score.py.
- A world FITS if it climbs when freeloaders are copied (watch, = E019) and does not
  climb when they are not (inert, = E021). 2 or more lost runs of 6 in either
  version make a world untestable, and it is left out.
- A soup fits if more than half of its testable worlds fit.
- Supported: at least 2/3 of the testable worlds fit, and more than half of the
  soups fit. Refuted: at most 1/3 of the worlds fit. Else inconclusive.
- No verdict with fewer than 6 testable worlds or fewer than 4 soups.
- If more than half of the control runs climb when freeloaders are copied, a
  "supported" becomes inconclusive.
"""
import collections, csv, glob, os, re, sys
from e021_score import run


def verdict(fits, control_share):
    """fits: {(soup, world): bool} for the testable worlds"""
    soups = collections.defaultdict(list)
    for (s, _), f in fits.items():
        soups[s].append(f)
    if len(fits) < 6 or len(soups) < 4:
        return "no verdict (too few worlds or soups)"
    n, good = sum(fits.values()), sum(2 * sum(v) > len(v) for v in soups.values())
    if 3 * n <= len(fits):
        return "refuted"
    if 3 * n >= 2 * len(fits) and 2 * good > len(soups):
        return "supported" if control_share <= 0.5 else "inconclusive (chance does it too)"
    return "inconclusive"


def score(d):
    worlds = sorted({tuple(map(int, re.search(r"soup(\d+)_w(\d+)_", f).groups()))
                     for f in glob.glob(os.path.join(d, "watch", "*.csv"))})
    fits, control = {}, {"watch": [], "inert": []}
    print("world,version,climb_first,climb_second,swing_of_6,lost_of_6,peak_pct,end_pct")
    for s, w in worlds:
        up, bad = {}, False
        for how in ("watch", "inert"):
            get = lambda arm: [run(list(csv.DictReader(open(os.path.join(d, how, f"{arm}_soup{s}_w{w}_r{r}.csv")))))
                               for r in (1, 2, 3)]
            a, b = get("first"), get("second")
            control[how] += [r[0] for r in get("label")]
            n = [sum(r[0] for r in x) for x in (a, b)]
            lost = sum(r[2] for r in a + b)
            up[how], bad = min(n) >= 2, bad or lost >= 2
            print(f"{s}_{w},{how},{n[0]},{n[1]},{sum(r[1] for r in a + b)},{lost},"
                  f"{' '.join(f'{r[3]:.0f}' for r in a + b)},{' '.join(f'{r[4]:.0f}' for r in a + b)}")
        if not bad:
            fits[s, w] = up["watch"] and not up["inert"]
        print(f"# {s}_{w}: {'untestable' if bad else 'fits' if fits[s, w] else 'does not fit'}")
    c = control["watch"]
    print(f"worlds {len(worlds)}, testable {len(fits)}, fit {sum(fits.values())}, soups {len({s for s, _ in fits})}")
    print(f"control runs that climb: {sum(c)} of {len(c)} with freeloaders copied, "
          f"{sum(control['inert'])} of {len(control['inert'])} without")
    print("E023, the climb needs freeloaders in new soups too:", verdict(fits, sum(c) / max(1, len(c))))


def test():
    f = lambda *x: {(i // 2, i): v for i, v in enumerate(x)}
    assert verdict(f(*[True] * 8), 0) == "supported" and "chance" in verdict(f(*[True] * 8), 0.6)
    assert verdict(f(*[False] * 8), 0) == "refuted" and verdict(f(*[True, False] * 4), 0) == "inconclusive"
    assert "no verdict" in verdict(f(*[True] * 6), 0) and "no verdict" in verdict({(i, 1): True for i in range(5)}, 0)
    many = {(1, i): True for i in range(8)} | {(s, 1): False for s in (2, 3, 4)}
    assert verdict(many, 0) == "inconclusive"
    print("score tests passed")


if __name__ == "__main__":
    test() if sys.argv[1:] == ["test"] else score(sys.argv[1])
