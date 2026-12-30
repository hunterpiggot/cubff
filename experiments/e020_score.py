#!/usr/bin/env python3
"""Scores E020 (E019 with every freeloader removed). Usage: e020_score.py OUT_DIR | test

Rule, fixed before the 81 test runs (2026-12-29 MST), after a pilot on soup 2
world 3, which is not in the test:
- A run's final share is the rare password's share of the two, averaged over the
  last five readings (rounds 36,000 to 40,000). The rare group "climbed back" if
  that is at least 25% and the two together never fall below 1,000 there. E019
  also asked for at most 75%; the pilot showed large swings, so that limit is
  dropped. E019 itself scores the same with it dropped: 9 of 9, control 0 of 27.
- A world passes if at least 2 of 3 repeats climb back from BOTH starts.
- A world is untestable if, from either start, 2 or more repeats end with the two
  groups below 1,000 (both passwords nearly gone).
- "Freeloaders are the reason" is supported if at most 3 of 9 worlds pass, refuted
  if at least 6 pass, else inconclusive. Fewer than 7 testable worlds: inconclusive.
- Chance control (one password, hidden label): if more than 13 of 27 runs climb
  back, chance alone does it, and a "refuted" becomes inconclusive.
"""
import csv, os, sys
from e019_score import ARMS, LAST, WORLDS


def final(rows, label):
    a, b = ("rare_label", "common_label") if label else ("rare", "common")
    got = [(int(r[a]), int(r[b])) for r in rows if int(r["epoch"]) in LAST]
    assert len(got) == 5, "run not finished"
    share = sum(100 * x / max(1, x + y) for x, y in got) / 5
    alive = min(x + y for x, y in got) >= 1000
    return share, share >= 25 and alive, alive


def verdict(passed, testable, control):
    if testable < 7:
        return "inconclusive (too few testable worlds)"
    if passed >= 6:
        return "inconclusive (chance does it too)" if control > 13 else "refuted"
    return "supported" if passed <= 3 else "inconclusive"


def score(d):
    passed = testable = control = 0
    print("soup,world,arm,final_pct_r1,r2,r3,climbed_of_3,groups_alive_of_3")
    for s, w in WORLDS:
        up, ok = {}, {}
        for arm in ARMS:
            res = [final(list(csv.DictReader(open(os.path.join(d, f"{arm}_soup{s}_w{w}_r{r}.csv")))),
                         arm == "label") for r in (1, 2, 3)]
            up[arm], ok[arm] = sum(x[1] for x in res), sum(x[2] for x in res)
            print(f"{s},{w},{arm}," + ",".join(f"{x[0]:.1f}" for x in res) + f",{up[arm]},{ok[arm]}")
        p, t = min(up["first"], up["second"]) >= 2, min(ok["first"], ok["second"]) >= 2
        passed += p
        testable += t
        control += up["label"]
        print(f"# soup {s} world {w}: {'climbs back from both starts' if p else 'no'}{'' if t else ' (untestable)'}")
    print(f"CONTROL: {control} of 27 runs climbed by chance; testable worlds: {testable} of 9")
    print(f"Rare group climbs back from both starts in {passed} of 9 worlds")
    print(f"E020, freeloaders are the reason: {verdict(passed, testable, control)}")


def test():
    def rows(x, y):
        return [dict(epoch=str(e), rare=str(x), common=str(y), rare_label="10", common_label="990")
                for e in range(0, 40001, 1000)]
    assert final(rows(900, 100), False) == (90.0, True, True)
    assert final(rows(240, 760), False)[1:] == (False, True)
    assert final(rows(500, 400), False)[1:] == (False, False)
    assert final(rows(900, 100), True)[:2] == (1.0, False)
    assert [verdict(n, 9, 0) for n in (3, 4, 5, 6)] == ["supported", "inconclusive", "inconclusive", "refuted"]
    assert "few" in verdict(0, 6, 0) and "chance" in verdict(9, 9, 14) and verdict(9, 9, 13) == "refuted"
    print("score tests passed")


if __name__ == "__main__":
    test() if sys.argv[1:] == ["test"] else score(sys.argv[1])
