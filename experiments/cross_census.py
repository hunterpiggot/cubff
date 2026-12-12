import csv, struct, sys, subprocess, collections, importlib.util
sys.path.insert(0, 'experiments')
spec = importlib.util.spec_from_file_location("pcs", "experiments/pair_census_summary.py")
src = open("experiments/pair_census_summary.py").read().split("ORDER = [")[0]
ns = {}; exec(src, ns); classify = ns["classify"]
def progs(s):
    d = open(f"results/E012/sample_seed{s}.dat", "rb").read()[24:]
    return [d[i*64:(i+1)*64] for i in range(len(d)//64)]
for a, b in [(2, 12), (2, 15), (12, 15)]:
    pa, pb = progs(a)[::2], progs(b)[::2]
    mix = pa + pb
    path = f"/tmp/x/mix_{a}_{b}.dat"
    open(path, "wb").write(struct.pack("<3Q", 0, len(mix), 1) + b"".join(mix))
    out = f"/tmp/x/c_{a}_{b}"
    subprocess.run(["bin/pair_census", path, out, "200000", "1"], check=True, stdout=subprocess.DEVNULL)
    n = len(pa)
    org = lambda i: a if int(i) < n else b
    tab = collections.defaultdict(collections.Counter)
    for r in csv.DictReader(open(out + ".meet.csv")):
        if r["kind"] != "pair": continue
        tab[(org(r["a"]), org(r["b"]))][classify(r)] += 1
    print(f"== soups {a} and {b}: first -> second : outcome shares")
    for k in sorted(tab):
        c = tab[k]; t = sum(c.values())
        print(f"  {k[0]:>2} first, {k[1]:>2} second (n={t}): " + "  ".join(f"{x} {c[x]/t:.1%}" for x in ["unchanged","first","second","both","minor","damage"]))
