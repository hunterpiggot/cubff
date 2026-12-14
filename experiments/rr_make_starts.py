#!/usr/bin/env python3
"""E014 round-robin soup mixing: build the 105 tagged 50/50 starting soups.

Soups: the 16 plain-BFF soups saved at epoch 16,000 under
ckpt/e007c_p1_seed<S>/0000016000.dat for S in SOUPS below (6 originals
used in earlier scouts + 10 new ones from soups_21_60, never mixed before).
Pairs: every pair (A, B) with A < B in SOUPS order that includes at least
one new soup; run ids 501..605 in that order. A is the lower-listed soup.
For each id this writes, via mix_starts.build (key "rr-<id>", FRAC 0.5):
  RUN_DIR/ckpt/rr_start_seed<id>/0000000000.dat + .tag, stub log,
and RUN_DIR/rr_manifest.csv (id,a,b,frac_a). Existing start soups are
checked and kept. Run on the coordinator: python3 rr_make_starts.py [RUN_DIR]
"""
import itertools, os, struct, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mix_starts import build  # noqa: E402

OLD = [2, 7, 10, 11, 12, 15]
NEW = [29, 30, 41, 42, 50, 52, 54, 55, 56, 58]
SOUPS = OLD + NEW
SRC = "ckpt/e007c_p1_seed%d/0000016000.dat"


def pairs():
    out = []
    for a, b in itertools.combinations(SOUPS, 2):
        if a in NEW or b in NEW:
            out.append((a, b))
    return [(501 + k, a, b) for k, (a, b) in enumerate(out)]


def main():
    run_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/alife/runs")
    rows = pairs()
    assert len(rows) == 105 and rows[-1][0] == 605
    with open(os.path.join(run_dir, "rr_manifest.csv"), "w") as man:
        man.write("id,a,b,frac_a\n")
        for rid, a, b in rows:
            man.write(f"{rid},{a},{b},0.5\n")
    for rid, a, b in rows:
        name = f"rr_start_seed{rid}"
        d = os.path.join(run_dir, "ckpt", name)
        dat, tag = os.path.join(d, "0000000000.dat"), os.path.join(d, "0000000000.tag")
        soup, tags, n = build(os.path.join(run_dir, SRC % a), os.path.join(run_dir, SRC % b), 0.5, f"rr-{rid}")
        header = struct.pack("<3Q", 0, n, 1)
        if os.path.exists(dat):
            if open(dat, "rb").read() != header + soup:
                sys.exit(f"{dat} exists but differs from the rebuilt soup")
        else:
            os.makedirs(d, exist_ok=True)
            open(dat, "wb").write(header + soup)
        open(tag, "wb").write(header + tags)
        log = os.path.join(run_dir, f"{name}.csv")
        if not os.path.exists(log):
            open(log, "w").write("epoch,stub,stub,higher_entropy\n1,0,0,9\n")
        print(rid, a, b, flush=True)


if __name__ == "__main__":
    main()
