#!/usr/bin/env python3
"""Picks the E023 worlds. Usage: e023_select.py NEW_WORLDS_DIR   (prints e.g. "3_1 9_2")

Reads the last line of every on_soupS_rR.badges.csv. A world is taken if two
password groups share it: at least 75% of copiers check, each of the two commonest
passwords has at least 20% of the checkers, together they have at least 90%, and
neither password contains the other. The nine worlds of E019 are exactly those this
picks from the 20 E018 worlds. Fixed 2026-12-30, before any new world was finished.
"""
import csv, glob, os, re, sys


def shared(r):
    n, a, b = int(r["checkers"]), r["badge1"], r["badge2"]
    if not n or not a or not b or n < 0.75 * int(r["copiers"]):
        return False
    x, y = int(r["n1"]), int(r["n2"])
    A, B = set(bytes.fromhex(a)), set(bytes.fromhex(b))
    return min(x, y) >= 0.2 * n and x + y >= 0.9 * n and not (A <= B or B <= A)


def pick(d):
    out = []
    for f in glob.glob(os.path.join(d, "on_soup*.badges.csv")):
        last = list(csv.DictReader(open(f)))[-1]
        if last["epoch"] == "200000" and shared(last):
            out.append(tuple(map(int, re.search(r"soup(\d+)_r(\d+)", f).groups())))
    return sorted(out)


if __name__ == "__main__":
    print(" ".join(f"{s}_{r}" for s, r in pick(sys.argv[1])))
