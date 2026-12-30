#!/usr/bin/env python3
"""Scores E019. Usage: e019_score.py OUT_DIR | test

Rule, fixed before any run (2026-12-29 MST):
- A run's final share is the rare group's share of the two groups, averaged over
  the last five readings (rounds 36,000 to 40,000). It is "back in the middle" if
  that is 25 to 75% and the two groups together never fall below 1,000 there.
- A world passes if at least 2 of 3 repeats are back in the middle BOTH when its
  first badge starts rare and when its second badge starts rare.
- Supported: at least 6 of 9 worlds pass. Refuted: at most 3. Else inconclusive.
- Chance control: same maps, both groups with the same badge, told apart only by
  a hidden label. If more than half of these 27 runs end back in the middle, the
  test cannot tell balance from chance, and a "supported" becomes inconclusive.
"""
import csv, os, sys

WORLDS = ((2, 2), (2, 4), (11, 1), (12, 1), (12, 2), (12, 3), (15, 1), (15, 2), (15, 4))
ARMS = ("first", "second", "label")
LAST = range(36000, 40001, 1000)


def final(rows, label):
    a, b = ("rare_label", "common_label") if label else ("rare", "common")
    got = [(int(r[a]), int(r[b])) for r in rows if int(r["epoch"]) in LAST]
    assert len(got) == 5, "run not finished"
    share = sum(100 * x / max(1, x + y) for x, y in got) / 5
    return share, 25 <= share <= 75 and min(x + y for x, y in got) >= 1000


def verdict(worlds, control_back):
    v = "supported" if worlds >= 6 else "refuted" if worlds <= 3 else "inconclusive"
    return "inconclusive (control)" if v == "supported" and control_back > 13 else v


def score(d):
    passed = control = 0
    print("soup,world,arm,rare_badge,start_pct,final_pct_r1,r2,r3,back_of_3")
    for s, w in WORLDS:
        back = {}
        for arm in ARMS:
            runs = [list(csv.DictReader(open(os.path.join(d, f"{arm}_soup{s}_w{w}_r{r}.csv"))))
                    for r in (1, 2, 3)]
            res = [final(x, arm == "label") for x in runs]
            r0 = runs[0][0]
            a, b = ("rare_label", "common_label") if arm == "label" else ("rare", "common")
            start = 100 * int(r0[a]) / (int(r0[a]) + int(r0[b]))
            back[arm] = sum(ok for _, ok in res)
            print(f"{s},{w},{arm},{r0['rare_badge']},{start:.1f},"
                  + ",".join(f"{x:.1f}" for x, _ in res) + f",{back[arm]}")
        ok = back["first"] >= 2 and back["second"] >= 2
        passed += ok
        control += back["label"]
        print(f"# soup {s} world {w}: {'pass' if ok else 'no'}")
    print(f"CONTROL: {control} of 27 runs back in the middle by chance")
    print(f"E019: {passed} of 9 worlds pass: {verdict(passed, control)}")


def test():
    def rows(x, y):
        return [dict(epoch=str(e), rare=str(x), common=str(y), rare_label="10", common_label="990")
                for e in range(0, 40001, 1000)]
    assert final(rows(300, 700), False) == (30.0, True)
    assert not final(rows(100, 900), False)[1] and not final(rows(800, 200), False)[1]
    assert not final(rows(300, 600), False)[1]          # groups too small
    assert final(rows(300, 700), True) == (1.0, False)  # label arm reads labels
    assert not final(rows(0, 0), False)[1]
    assert [verdict(n, 0) for n in (3, 4, 5, 6)] == ["refuted", "inconclusive", "inconclusive", "supported"]
    assert verdict(9, 14) == "inconclusive (control)" and verdict(9, 13) == "supported"
    print("score tests passed")


if __name__ == "__main__":
    test() if sys.argv[1:] == ["test"] else score(sys.argv[1])
