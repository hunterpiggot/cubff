#!/usr/bin/env python3
"""Exploratory: E019/E020 real arms counted by badge and by family line (saved CSVs only).
Shares are rare/(rare+common); readings with <1000 in the two groups are skipped.
Usage: lines.py E019_OUT E020_OUT PER_RUN_CSV"""
import csv, glob, os, statistics as st, sys

def share(R, a, b):
    return [(int(r['epoch']), 100*int(r[a])/(int(r[a])+int(r[b]))) for r in R if int(r[a])+int(r[b]) >= 1000]

def feats(R, a, b):
    s = [x for _, x in share(R, a, b)]
    i = s.index(max(s)); last = R[-5:]
    tot = [int(r[a])+int(r[b]) for r in last]
    e, z = R[-1], 0
    ra, rb = int(e[a]), int(e[b])
    return dict(peak=max(s), over50=max(s) > 50, crash=max(s) >= 75 and min(s[i:]) < 25,
                gone=min(tot) < 1000, end_total=tot[-1], end_share=100*ra/max(1, ra+rb),
                rare_out=ra == 0, common_out=rb == 0, range=max(s)-min(s), sd=st.pstdev(s))

out = csv.writer(open(sys.argv[3], 'w')); head = None
for exp, d in (('E019', sys.argv[1]), ('E020', sys.argv[2])):
    for kind in ('real', 'control'):
        B, L = [], []
        for f in sorted(glob.glob(os.path.join(d, '*.csv'))):
            n = os.path.basename(f)[:-4]
            if n.startswith('label') != (kind == 'control'): continue
            R = list(csv.DictReader(open(f)))
            l = feats(R, 'rare_label', 'common_label'); L.append(l)
            b = feats(R, 'rare', 'common') if kind == 'real' else None
            if b: B.append(b)
            for how, x in (('badge', b), ('line', l)):
                if not x: continue
                if not head: head = list(x); out.writerow(['exp', 'run', 'count_by']+head)
                out.writerow([exp, n, how]+[round(v, 1) if isinstance(v, float) else int(v) for v in x.values()])
        for how, X in (('badge', B), ('line', L)):
            if not X: continue
            c = lambda k: sum(bool(x[k]) for x in X)
            print(exp, kind, how, len(X), 'runs | over50', c('over50'), '| crash', c('crash'), '| both gone', c('gone'),
                  '| rare extinct', c('rare_out'), '| common extinct', c('common_out'),
                  '| median range %.0f sd %.0f' % (st.median(x['range'] for x in X), st.median(x['sd'] for x in X)))
        if kind == 'real':
            print('  badge-crash runs that also crash by line:', sum(b['crash'] and l['crash'] for b, l in zip(B, L)),
                  '; both-gone-by-badge runs: line totals', [l['end_total'] for b, l in zip(B, L) if b['gone']],
                  'one line extinct:', sum(b['gone'] and (l['rare_out'] or l['common_out']) for b, l in zip(B, L)),
                  '; one line extinct overall:', sum(l['rare_out'] or l['common_out'] for l in L),
                  '; line end share 25-75:', sum(25 <= l['end_share'] <= 75 for l in L))
