#!/usr/bin/env python3
"""Scores E018 with the rule fixed before the runs. Usage: e018_score.py OUT_DIR"""
import csv, os, sys

SOUPS, REPS = (2, 7, 11, 12, 15), (1, 2, 3, 4)


def load(path):
    return [r for r in csv.DictReader(open(path))]


def share(rows, epoch):
    """% of copiers that check; 0 if the world has no copiers left by then."""
    for r in rows:
        if int(r["epoch"]) == epoch:
            return 100 * int(r["checkers"]) / max(1, int(r["copiers"]))
    return 0.0


def changes(rows):
    """[(round, badge)] each time a badge holds at least half of the checkers at
    two readings in a row after a different badge did."""
    held, prev, out = None, None, []
    for r in rows:
        n = int(r["checkers"])
        top = r["badge1"] if n and 2 * int(r["n1"]) >= n else None
        if top and top == prev and top != held:
            if held is not None:
                out.append((int(r["epoch"]), top))
            held = top
        prev = top
    return out


def name(h):
    b = bytes.fromhex(h)
    return b.decode() if all(33 <= c < 127 for c in b) else "0x" + h


def score(d):
    passed_soups, checking, moving = 0, 0, 0
    print("soup,repeat,off_pct,on_pct,gap,pair_passes,last_round,changes_after_20000")
    for s in SOUPS:
        ok = 0
        for r in REPS:
            on = load(os.path.join(d, f"on_soup{s}_r{r}.badges.csv"))
            off = load(os.path.join(d, f"off_soup{s}_r{r}.badges.csv"))
            a, b = share(off, 20000), share(on, 20000)
            good = b - a >= 20
            late = [c for c in changes(on) if c[0] > 20000]
            ok += good
            checking += good
            moving += good and bool(late)
            print(f"{s},{r},{a:.1f},{b:.1f},{b - a:.1f},{int(good)},{on[-1]['epoch']},"
                  + " ".join(f"{e}:{name(h)}" for e, h in late))
        passed_soups += ok >= 3
        print(f"# soup {s}: {ok} of 4 pairs pass")
    v1 = "supported" if passed_soups >= 4 else "refuted" if passed_soups <= 2 else "inconclusive"
    print(f"QUESTION 1: {passed_soups} of 5 soups pass: {v1}")
    f = moving / max(1, checking)
    v2 = ("inconclusive (fewer than 8 worlds)" if checking < 8 else
          "supported" if f >= .5 else "refuted" if f <= .2 else "inconclusive")
    print(f"QUESTION 2: {moving} of {checking} checking worlds change badge: {v2}")


def test():
    row = lambda e, b, n1, n=100: dict(epoch=str(e), copiers="100", checkers=str(n), badge1=b, n1=str(n1))
    seq = lambda *x: [row(2000 * i, *y) for i, y in enumerate(x)]
    K, L = ("4b", 90), ("4c", 90)
    assert changes(seq(K, K, K)) == []
    assert changes(seq(K, K, L, K, K)) == []                 # one reading is not a change
    assert changes(seq(K, K, L, L, L)) == [(6000, "4c")]
    assert changes(seq(K, K, ("4c", 40), L, L, K, K)) == [(8000, "4c"), (12000, "4b")]
    assert changes(seq(("4b", 40), ("4c", 40), L, L)) == []  # the first holder is no change
    assert share(seq(K), 20000) == 0.0
    print("score tests passed")


if __name__ == "__main__":
    test() if sys.argv[1:] == ["test"] else score(sys.argv[1])
