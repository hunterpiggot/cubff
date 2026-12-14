#!/usr/bin/env python3
"""Soup mixing: build a mixed starting soup and its hidden origin tags.

Takes round(n * FRAC) random programs from soup A and the rest from soup B,
shuffles them (the same recipe as b7/b8_make_starts.py, so with the same KEY
it rebuilds those soups byte for byte) and writes, in RUN_DIR/ckpt/<NAME>/:
  0000000000.dat  the mixed soup (CuBFF save format)
  0000000000.tag  one origin bit per soup byte: 0 = from A, 1 = from B
and a stub log RUN_DIR/<NAME>.csv so run_seeds.sh can --load it.
run_seeds.sh passes the .tag to the simulator (--origin_tags) whenever it
sits next to the starting soup, and the run then logs and saves the tags.

If the .dat already exists it is not rewritten: the script rebuilds it in
memory, checks it is identical, and only adds the missing .tag (so starting
soups that were made before tags existed can be tagged afterwards).

Usage: mix_starts.py RUN_DIR NAME A.dat B.dat FRAC KEY
  e.g. mix_starts.py ~/alife/runs b8_start_seed441 \\
         ckpt/e010_ctl_r1_seed2/0000048000.dat \\
         ckpt/e010_ctl_r1_seed7/0000048000.dat 0.5 b8-441
  (A and B may be relative to RUN_DIR.)
"""
import os, random, struct, sys

T = 64  # program length


def load(path):
    data = open(path, "rb").read()
    n = struct.unpack("<3Q", data[:24])[1]
    assert len(data) == 24 + T * n, path
    return n, data[24:]


def build(a_path, b_path, frac, key):
    """Returns (soup bytes, packed tag bytes, n)."""
    rng = random.Random(key)
    n, a = load(a_path)
    na = int(round(n * frac))
    progs = [(a[T * k:T * k + T], 0) for k in rng.sample(range(n), na)]
    nb, b = load(b_path)
    assert nb == n, "A and B must have the same number of programs"
    progs += [(b[T * k:T * k + T], 1) for k in rng.sample(range(n), n - na)]
    rng.shuffle(progs)  # the permutation depends only on len(progs)
    soup = b"".join(p for p, _ in progs)
    tags = b"".join((b"\xff" if o else b"\x00") * (T // 8) for _, o in progs)
    return soup, tags, n


def main():
    if len(sys.argv) != 7:
        sys.exit(__doc__)
    run_dir, name, pa, pb, frac, key = sys.argv[1:]
    pa, pb = (p if os.path.isabs(p) else os.path.join(run_dir, p) for p in (pa, pb))
    soup, tags, n = build(pa, pb, float(frac), key)
    d = os.path.join(run_dir, "ckpt", name)
    dat, tag = os.path.join(d, "0000000000.dat"), os.path.join(d, "0000000000.tag")
    header = struct.pack("<3Q", 0, n, 1)
    if os.path.exists(dat):
        if open(dat, "rb").read() != header + soup:
            sys.exit(f"{dat} exists but differs from the rebuilt soup; not tagging it")
    else:
        os.makedirs(d, exist_ok=True)
        open(dat, "wb").write(header + soup)
    open(tag, "wb").write(header + tags)
    log = os.path.join(run_dir, f"{name}.csv")
    if not os.path.exists(log):
        open(log, "w").write("epoch,stub,stub,higher_entropy\n1,0,0,9\n")
    print(name, "A share", frac, "->", tag)


if __name__ == "__main__":
    main()
