"""E020, exploratory: commonest password in each finished map. Run in results/e020."""
import csv,statistics as S
for e in('e019','e020'):
  C=list(csv.reader(open(f'census_{e}.csv'))); L=list(csv.reader(open(f'slackers_{e}.csv')))
  for k in(1,0):
    c=[r for r in C if ('label' in r[0])!=bool(k)]; l=[r for r in L if ('label' in r[0])!=bool(k)]
    new=0;tl=[];longs=[];ll=[]
    for r in c:
      n=r[0].split('/')[-1]; R=next(csv.DictReader(open(f'../{e}/{n}.csv')))
      s={R['rare_badge'],R['common_badge']}
      b=[(r[i],int(r[i+1])) for i in range(5,len(r)-1,2) if r[i]]
      new+= b[0][0] not in s; tl.append(len(b[0][0])//2)
      longs.append(any(len(x[0])>=40 for x in b)); ll+=[len(x[0])//2 for x in b if len(x[0])>=40]
    print(e,'real' if k else 'ctrl',len(c),'top new',new,'top is >=20 different bytes',sum(t>=20 for t in tl),'any top5 long',sum(longs),'long lengths',(min(ll),S.median(ll),max(ll)) if ll else None,'top len',sorted(tl)[::9],'badges med',S.median(int(r[4]) for r in c),'slack med %.1f max %.1f'%(S.median(float(r[2]) for r in l),max(float(r[2]) for r in l)))
