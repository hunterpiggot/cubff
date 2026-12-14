#!/usr/bin/env python3
"""E012 pair-outcome census: classify meetings and print the summary.

Usage: pair_census_summary.py OUT_PREFIX [OUT_PREFIX ...]
Reads OUT_PREFIX.fam.csv and OUT_PREFIX.meet.csv from experiments/pair_census.
Classes (pre-registered, 75% = 48 of 64 bytes, best alignment):
  unchanged  both programs byte-identical after the meeting
  first      first replaces second: B changed, B' matches A in >= 48 bytes and
             more than B did, and A' still matches A in >= 48
  second     second replaces first (mirror)
  both       both of the above
  minor      something changed, no replacement, both still match their own
             original in >= 48 bytes
  damage     anything else
Replicator: replaces a random partner in >= 2 of its 4 meetings with random
programs (2 as first, 2 as second).
"""
import collections, csv, math, sys

CUT = 48

def classify(r):
    ca, cb = int(r["chg_a"]), int(r["chg_b"])
    if ca == 0 and cb == 0:
        return "unchanged"
    ab = int(r["ab_best"])
    first = cb > 0 and int(r["b2a_best"]) >= CUT and int(r["b2a_best"]) > ab \
        and int(r["a2a_best"]) >= CUT
    second = ca > 0 and int(r["a2b_best"]) >= CUT and int(r["a2b_best"]) > ab \
        and int(r["b2b_best"]) >= CUT
    if first and second:
        return "both"
    if first:
        return "first"
    if second:
        return "second"
    if int(r["a2a_best"]) >= CUT and int(r["b2b_best"]) >= CUT:
        return "minor"
    return "damage"

def wilson(k, n):
    if n == 0:
        return (float("nan"),) * 2
    z, p = 1.96, k / n
    d = 1 + z * z / n
    c = p + z * z / (2 * n)
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n))
    return (c - h) / d, (c + h) / d

ORDER = ["unchanged", "first", "second", "both", "minor", "damage"]

def shares(counter):
    n = sum(counter.values())
    return "  ".join(f"{k} {counter[k] / n:6.1%}" for k in ORDER) if n else "none"

for prefix in sys.argv[1:]:
    fam = {int(r["s"]): r for r in csv.DictReader(open(prefix + ".fam.csv"))}
    meets = list(csv.DictReader(open(prefix + ".meet.csv")))
    for r in meets:
        r["cls"] = classify(r)
    wins = collections.Counter()
    for r in meets:
        if r["kind"] == "noiseB" and r["cls"] == "first":
            wins[int(r["a"])] += 1
        if r["kind"] == "noiseA" and r["cls"] == "second":
            wins[int(r["b"])] += 1
    rep = {s for s in fam if wins[s] >= 2}
    fsize = collections.Counter(int(r["family"]) for r in fam.values())
    common = [k for k, n in fsize.most_common() if n >= math.ceil(len(fam) / 100)]
    print(f"=== {prefix}")
    print(f"sampled {len(fam)}, replicators {len(rep)} ({len(rep) / len(fam):.1%}), "
          f"families {len(fsize)}, common families {len(common)}")
    pairs = [r for r in meets if r["kind"] == "pair"]
    allc = collections.Counter(r["cls"] for r in pairs)
    print(f"all pair meetings ({len(pairs)}): {shares(allc)}")
    repl_all = allc["first"] + allc["second"] + allc["both"]
    print(f"f (share of all meetings ending in a replacement): {repl_all / max(len(pairs), 1):.3f}")
    rr = [r for r in pairs if int(r["a"]) in rep and int(r["b"]) in rep]
    rrc = collections.Counter(r["cls"] for r in rr)
    print(f"replicator x replicator ({len(rr)}): {shares(rrc)}")
    changed = len(rr) - rrc["unchanged"]
    k = rrc["first"] + rrc["second"] + rrc["both"]
    lo, hi = wilson(k, changed)
    print(f"PRE-REGISTERED: replacements among changing replicator meetings = "
          f"{k}/{changed} = {k / changed if changed else float('nan'):.1%} "
          f"(95% CI {lo:.1%} to {hi:.1%})")
    one = rrc["first"] + rrc["second"]
    lo, hi = wilson(rrc["first"], one)
    print(f"position: first program is the replacer in {rrc['first']}/{one} = "
          f"{rrc['first'] / one if one else float('nan'):.1%} (95% CI {lo:.1%} to {hi:.1%})")
    for kind in ("self", "noiseB", "noiseA"):
        c = collections.Counter(r["cls"] for r in meets if r["kind"] == kind
                                and (int(r["a"]) in rep or int(r["b"]) in rep))
        print(f"replicators, {kind:7s}: {shares(c)}")
    same = collections.Counter()
    diff = collections.Counter()
    for r in rr:
        fa, fb = fam[int(r["a"])]["family"], fam[int(r["b"])]["family"]
        (same if fa == fb else diff)[r["cls"]] += 1
    print(f"same family ({sum(same.values())}):      {shares(same)}")
    print(f"different family ({sum(diff.values())}): {shares(diff)}")
    print("by common family pair (first family, second family): n, then shares; "
          "size = members in sample, push/pull = share whose running code has . or ,")
    for k in common:
        mem = [r for r in fam.values() if int(r["family"]) == k]
        print(f"  family {k}: size {len(mem)}, replicators "
              f"{sum(int(r['s']) in rep for r in mem)}, "
              f"push {sum(int(r['has_push']) for r in mem) / len(mem):.0%}, "
              f"pull {sum(int(r['has_pull']) for r in mem) / len(mem):.0%}, "
              f"run length {sum(int(r['run_len']) for r in mem) / len(mem):.1f}")
    table = collections.defaultdict(collections.Counter)
    for r in pairs:
        fa, fb = int(fam[int(r["a"])]["family"]), int(fam[int(r["b"])]["family"])
        if fa in common and fb in common:
            table[(fa, fb)][r["cls"]] += 1
    for (fa, fb), c in sorted(table.items()):
        n = sum(c.values())
        if n >= 30:
            print(f"  {fa:>3} x {fb:<3} n={n:6d}  {shares(c)}")
