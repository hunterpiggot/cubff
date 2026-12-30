#!/usr/bin/env python3
"""Scores E022 (E021's block split in two). Usage: e022_score.py OUT_DIR | test

A worker copies its own kind. A HALF freeloader does not, but its mirror image
does. A FULL freeloader does not, and nor does its mirror image. E021 blocked the
copying of both, and the rare group climbed in 0 of 9 worlds. E022 blocks one type
at a time; failed copies cost a spot in both versions, as in E019 and E021.

Rule, fixed before any E022 run (2026-12-30 MST). Share, a climbing run, a lost
run, a climbing world and a testable world are exactly as in e021_score.py.
- In each version the climb SURVIVES if at least 6 of 9 worlds climb and is GONE
  if at most 3 do; else, or with fewer than 7 testable worlds, it is unclear. If
  more than 13 of 27 control runs climb, "survives" becomes unclear.
- Hypothesis: either type alone is enough, so the climb survives in both versions.
  Supported if it survives in both, refuted if it is gone in at least one, else
  inconclusive.
- What each pair of answers means:
  survives without full, survives without half: either type is enough
  survives without full, gone without half:     half freeloaders are what matters
  gone without full, survives without half:     full freeloaders are what matters
  gone in both:                                 both types are needed together
Exploratory, not judged: swings, and who copies whom.
"""
import csv, os, sys
from e019_score import WORLDS
from e021_score import run


def state(climb, testable, control):
    if testable < 7 or 3 < climb < 6 or (climb >= 6 and control > 13):
        return "unclear"
    return "survives" if climb >= 6 else "gone"


def verdict(a, b):
    return "refuted" if "gone" in (a, b) else "supported" if a == b == "survives" else "inconclusive"


MEANS = {("survives", "survives"): "either type is enough", ("survives", "gone"): "half freeloaders are what matters",
         ("gone", "survives"): "full freeloaders are what matters", ("gone", "gone"): "both types are needed together"}


def version(d):
    climb = ok = control = 0
    print("world,climb_first,climb_second,swing_of_6,lost_of_6,peak_pct,end_pct")
    for s, w in WORLDS:
        get = lambda arm: [run(list(csv.DictReader(open(os.path.join(d, f"{arm}_soup{s}_w{w}_r{r}.csv")))))
                           for r in (1, 2, 3)]
        a, b, c = get("first"), get("second"), get("label")
        up, lost = [sum(r[0] for r in x) for x in (a, b)], sum(r[2] for r in a + b)
        climb += min(up) >= 2
        ok += lost < 2
        control += sum(r[0] for r in c)
        print(f"{s}_{w},{up[0]},{up[1]},{sum(r[1] for r in a + b)},{lost},{' '.join(f'{r[3]:.0f}' for r in a + b)},"
              f"{' '.join(f'{r[4]:.0f}' for r in a + b)}")
    got = state(climb, ok, control)
    print(f"worlds that climb {climb} of 9; testable {ok} of 9; control runs that climb {control} of 27: climb {got}\n")
    return got


def score(d):
    got = []
    for how, name in (("nofull", "full freeloaders never copied"), ("nohalf", "half freeloaders never copied")):
        print("#", name)
        got.append(version(os.path.join(d, how)))
    print("Hypothesis, either type alone is enough:", verdict(*got))
    print("Meaning:", MEANS.get(tuple(got), "not settled"))


def test():
    assert [state(c, 9, 0) for c in (0, 3, 4, 5, 6, 9)] == ["gone"] * 2 + ["unclear"] * 2 + ["survives"] * 2
    assert state(9, 6, 0) == state(0, 6, 0) == state(9, 9, 14) == "unclear" and state(0, 9, 14) == "gone"
    assert verdict("survives", "survives") == "supported" and verdict("gone", "unclear") == "refuted"
    assert verdict("survives", "unclear") == "inconclusive"
    print("score tests passed")


if __name__ == "__main__":
    test() if sys.argv[1:] == ["test"] else score(sys.argv[1])
