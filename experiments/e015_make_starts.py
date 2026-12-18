#!/usr/bin/env python3
"""E015 (follow-up to E014 round-robin): build the start soups for
  rr_rep  repeat test: every DECIDED mature E014 pair run again from the
          SAME E014 start soup (+ tags) with a new random seed only
          (id = E014 id + 200), 16,384 epochs, origin tags.
  rr_ext  extend the ties: every UNDECIDED mature E014 pair continued from
          its epoch-16,384 soup (+ tags) to 32,768 epochs, same id and seed,
          so the run is an exact continuation of the E014 run.
Mature = both soups score >= 90% in the E014 census (2 12 15 41 42 50 52 54
55 56); decided = winner holds >= 75% of tagged programs (A + B) at 16,384.
These are the E014 pre-registered definitions.

Mature pairs whose E014 log is not in RUN_DIR are skipped and listed (Dec
18: the 3050 was offline, so the PC ran the pairs it held a copy of).
Writes RUN_DIR/ckpt/rr_rep_start_seed<id>/0000000000.dat+.tag,
RUN_DIR/ckpt/rr_ext_start_seed<id>/0000016384.dat+.tag, stub logs, and
RUN_DIR/e015_manifest.csv (set,id,e014_id,a,b,e014_a_share). Prints the two
id lists for experiments.sh. Run on the coordinator: python3 e015_make_starts.py [RUN_DIR]
"""
import csv, os, shutil, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rr_make_starts import pairs, SRC  # noqa: E402

MATURE = {2, 12, 15, 41, 42, 50, 52, 54, 55, 56}
END = 16384


def final_share(run_dir, rid):
    """A's share of tagged programs at epoch END+1 (last log row)."""
    rows = list(csv.DictReader(open(os.path.join(run_dir, f"rr_mix_seed{rid}.csv"))))
    r = rows[-1]
    assert int(r["epoch"]) >= END, (rid, r["epoch"])
    a, b = float(r["origin_a_progs"]), float(r["origin_b_progs"])
    return a / (a + b)


def main():
    run_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/alife/runs")
    rep, ext, man, missing = [], [], [], []
    for rid, a, b in pairs():
        if a not in MATURE or b not in MATURE:
            continue
        if not os.path.exists(os.path.join(run_dir, f"rr_mix_seed{rid}.csv")):
            missing.append(rid)  # E014 log not on this machine: skipped
            continue
        s = final_share(run_dir, rid)
        if max(s, 1 - s) >= 0.75:
            new = rid + 200
            name = f"rr_rep_start_seed{new}"
            d = os.path.join(run_dir, "ckpt", name)
            os.makedirs(d, exist_ok=True)
            src = os.path.join(run_dir, "ckpt", f"rr_start_seed{rid}", "0000000000")
            for ext_ in (".dat", ".tag"):
                shutil.copyfile(src + ext_, os.path.join(d, "0000000000" + ext_))
            stub = "epoch,stub,stub,higher_entropy\n1,0,0,9\n"
            rep.append(new)
            man.append(("rep", new, rid, a, b, s))
        else:
            src = os.path.join(run_dir, "ckpt", f"rr_mix_seed{rid}", f"{END:010d}")
            name = f"rr_ext_start_seed{rid}"
            d = os.path.join(run_dir, "ckpt", name)
            os.makedirs(d, exist_ok=True)
            for ext_ in (".dat", ".tag"):
                shutil.copyfile(src + ext_, os.path.join(d, f"{END:010d}{ext_}"))
            stub = f"epoch,stub,stub,higher_entropy\n{END + 1},0,0,9\n"
            ext.append(rid)
            man.append(("ext", rid, rid, a, b, s))
        log = os.path.join(run_dir, f"{name}.csv")
        if not os.path.exists(log):
            open(log, "w").write(stub)
    with open(os.path.join(run_dir, "e015_manifest.csv"), "w") as f:
        f.write("set,id,e014_id,a,b,e014_a_share\n")
        for row in man:
            f.write("%s,%d,%d,%d,%d,%.4f\n" % row)
    print(f"rr_rep ({len(rep)}): {' '.join(map(str, rep))}")
    print(f"rr_ext ({len(ext)}): {' '.join(map(str, ext))}")
    print(f"skipped, no E014 log here ({len(missing)}): {' '.join(map(str, missing))}")


if __name__ == "__main__":
    main()
