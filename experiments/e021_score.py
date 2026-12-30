#!/usr/bin/env python3
"""Scores E021 (E019, but nobody can copy a freeloader). Usage: e021_score.py OUT_DIR | test

Rule, fixed before any E021 run (2026-12-29 MST). It follows DESCENDANTS (hidden
labels), not passwords, because groups change password. Share = the rare group's
descendants among the password-checking programs of both groups, one reading per
1,000 rounds.
- A run CLIMBS if the share is at least 25% in 3 readings in a row. (It starts at 10%.)
- A run SWINGS if it climbs and then either the share is at least 75% at some
  reading and at most 25% at a later one, or one group has no such descendants
  left at round 40,000.
- A world climbs if at least 2 of 3 repeats climb from BOTH starts. It swings if
  at least 4 of its 6 runs swing.
- A run with fewer than 1,000 checking programs in the two groups at any reading
  counts as lost. 2 or more lost runs of 6 make a world untestable. Fewer than 7
  testable worlds: no verdict.
Question 1, freeloaders cause the climb: supported if at most 3 of 9 worlds climb,
refuted if at least 6 do, else inconclusive. If more than 13 of 27 control runs
climb, a "refuted" becomes inconclusive.
Question 2, freeloaders steady the balance (judged only if at least 6 worlds
climb): supported if at least 6 of 9 worlds swing, refuted if at most 3 do.
Same measure on the old runs: E019 9 climb, 0 swing; E020 9 climb, 8 swing.
"""
import csv, os, sys
from e019_score import WORLDS


def run(rows):
    x = [(int(r["rare_label"]), int(r["common_label"])) for r in rows]
    assert len(x) == 41 and int(rows[-1]["epoch"]) == 40000, "run not finished"
    if min(a + b for a, b in x) < 1000:
        return False, False, True, 0.0, 0.0
    s = [100 * a / (a + b) for a, b in x]
    k = next((i for i in range(len(s) - 2) if min(s[i:i + 3]) >= 25), None)
    hi = next((i for i, v in enumerate(s) if v >= 75), len(s))
    crash = any(v <= 25 for v in s[hi:])
    return k is not None, k is not None and (crash or 0 in x[-1]), False, max(s), s[-1]


def verdicts(climb, swing, testable, control):
    if testable < 7:
        return ("no verdict (too few testable worlds)",) * 2
    q1 = "supported" if climb <= 3 else "inconclusive" if climb < 6 else \
        "inconclusive (chance does it too)" if control > 13 else "refuted"
    q2 = "not judged" if climb < 6 else "supported" if swing >= 6 else \
        "refuted" if swing <= 3 else "inconclusive"
    return q1, q2


def score(d):
    n = dict(climb=0, swing=0, ok=0, control=0)
    print("world,climb_first,climb_second,swing_of_6,lost_of_6,peak_pct,end_pct")
    for s, w in WORLDS:
        get = lambda arm: [run(list(csv.DictReader(open(os.path.join(d, f"{arm}_soup{s}_w{w}_r{r}.csv")))))
                           for r in (1, 2, 3)]
        a, b, c = get("first"), get("second"), get("label")
        up = [sum(r[0] for r in x) for x in (a, b)]
        sw, lost = sum(r[1] for r in a + b), sum(r[2] for r in a + b)
        n["climb"] += min(up) >= 2
        n["swing"] += sw >= 4
        n["ok"] += lost < 2
        n["control"] += sum(r[0] for r in c)
        print(f"{s}_{w},{up[0]},{up[1]},{sw},{lost},{' '.join(f'{r[3]:.0f}' for r in a + b)},"
              f"{' '.join(f'{r[4]:.0f}' for r in a + b)}")
    q1, q2 = verdicts(n["climb"], n["swing"], n["ok"], n["control"])
    print(f"testable worlds {n['ok']} of 9; control runs that climb {n['control']} of 27")
    print(f"worlds that climb {n['climb']} of 9; worlds that swing {n['swing']} of 9")
    print(f"Q1, freeloaders cause the climb: {q1}")
    print(f"Q2, freeloaders steady the balance: {q2}")


def test():
    def r(shares):
        s = (shares + [shares[-1]] * 41)[:41]
        return [dict(epoch=str(1000 * i), rare_label=str(10 * v), common_label=str(1000 - 10 * v)) for i, v in enumerate(s)]
    assert run(r([10, 20, 30, 30, 30, 50]))[:3] == (True, False, False)
    assert run(r([10, 30, 30, 20, 10]))[:2] == (False, False)
    assert run(r([10, 40, 80, 90, 60, 20, 50]))[:2] == (True, True)
    assert run(r([10, 40, 60, 100]))[:2] == (True, True)
    assert run(r([10, 5, 0]))[:2] == (False, False)
    assert run(r([10, 40, 60, 80, 70]))[:2] == (True, False)
    x = r([10, 40, 60]); x[5]["common_label"] = "1"; x[5]["rare_label"] = "9"
    assert run(x)[:3] == (False, False, True)
    assert verdicts(3, 9, 9, 0) == ("supported", "not judged")
    assert verdicts(9, 6, 9, 0) == ("refuted", "supported") and verdicts(9, 3, 9, 0)[1] == "refuted"
    assert verdicts(5, 0, 9, 0)[0] == "inconclusive" and "chance" in verdicts(9, 9, 9, 14)[0]
    assert "no verdict" in verdicts(9, 9, 6, 0)[0]
    print("score tests passed")


if __name__ == "__main__":
    test() if sys.argv[1:] == ["test"] else score(sys.argv[1])
