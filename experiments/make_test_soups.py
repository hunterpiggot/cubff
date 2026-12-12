#!/usr/bin/env python3
"""Known-answer soups for the variety-measure check (after E009).

Usage: make_test_soups.py SOURCE.dat OUTDIR
Reads a saved CuBFF soup (3 x size_t header, then 64-byte programs) and writes
three soups with the same header into OUTDIR:
  shuffled.dat  every byte of the soup moved to a random place (same byte
                counts, no programs left)
  random.dat    uniform random bytes
  mono.dat      the soup's most common program copied into every slot
"""
import collections, os, random, struct, sys

src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
data = open(src, "rb").read()
header, soup = data[:24], bytearray(data[24:])
_, n, _ = struct.unpack("<3Q", header)
assert len(soup) == n * 64, (len(soup), n)
rng = random.Random(12345)

shuf = bytearray(soup)
rng.shuffle(shuf)
open(os.path.join(out, "shuffled.dat"), "wb").write(header + shuf)
open(os.path.join(out, "random.dat"), "wb").write(
    header + bytes(rng.getrandbits(8) for _ in range(len(soup))))
top, count = collections.Counter(
    bytes(soup[i * 64:(i + 1) * 64]) for i in range(n)).most_common(1)[0]
open(os.path.join(out, "mono.dat"), "wb").write(header + top * n)
print(f"{src}: {n} programs; most common program x{count}")
