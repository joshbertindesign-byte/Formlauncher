# Adds the hollow chambers (depth-1 loops of library/outlines.json) to src/outlines/PART.json as "holes", in the outline's own frame.
import json, os, sys, math
L = json.load(open('library/outlines.json')); MAP = {'500':'500','502':'502','803':'803','817':'817','818B':'818','P014134':'PO14134','P014067':'PO14067','V816B':'V816'}
def inside(pt, poly):
    x, y = pt; c = False; n = len(poly)
    for i in range(n):
        x1, y1 = poly[i]; x2, y2 = poly[(i+1) % n]
        if (y1 > y) != (y2 > y) and x < (x2-x1)*(y-y1)/(y2-y1)+x1: c = not c
    return c
def bb(p): xs=[a[0] for a in p]; ys=[a[1] for a in p]; return min(xs),max(xs),min(ys),max(ys)
D8 = [lambda x,y:(x,y),lambda x,y:(-x,y),lambda x,y:(x,-y),lambda x,y:(-x,-y),lambda x,y:(y,x),lambda x,y:(-y,x),lambda x,y:(y,-x),lambda x,y:(-y,-x)]
# optional: python addholes.py PART=loops.json  (loops from tools/pdfloops.py: biggest loop = outline, the others inside it = chambers)
ONLY = dict(a.split('=', 1) for a in sys.argv[1:]) if len(sys.argv) > 1 else {}
for part, key in ([(p, MAP.get(p)) for p in ONLY] if ONLY else MAP.items()):
    f = 'src/outlines/%s.json' % part; o = json.load(open(f))
    if part in ONLY:
        LL = sorted(json.load(open(ONLY[part]))['loops'], key=lambda l: -l['area']); outer = LL[0]['pts']
        holes = [l['pts'] for l in LL[1:] if inside((sum(p[0] for p in l['pts'])/len(l['pts']), sum(p[1] for p in l['pts'])/len(l['pts'])), outer)]
    else: e = L[key]; outer = e['loops'][0]['pts']; holes = [l['pts'] for l in e['loops'] if l['depth'] == 1]
    ox0, ox1, oy0, oy1 = bb(o['pts']); best = None
    for d in D8:
        T = [d(*p) for p in outer]; x0, x1, y0, y1 = bb(T)
        sx = (ox1-ox0)/(x1-x0); sy = (oy1-oy0)/(y1-y0)
        if abs(sx/sy-1) > .03: continue
        s = (sx+sy)/2; tf = lambda p, d=d, s=s, x0=x0, y0=y0: (lambda q: ((q[0]-x0)*s+ox0, (q[1]-y0)*s+oy0))(d(*p))
        T2 = [tf(p) for p in outer]; n = 70; hit = tot = 0
        for i in range(n):
            for j in range(n):
                q = (ox0+(i+.5)*(ox1-ox0)/n, oy0+(j+.5)*(oy1-oy0)/n); a = inside(q, T2); b = inside(q, o['pts']); hit += (a and b); tot += (a or b)
        iou = hit/tot if tot else 0
        if best is None or iou > best[0]: best = (iou, tf)
    iou, tf = best; print(part, 'match IoU %.3f' % iou, 'holes', len(holes), end=' ')
    if iou < .9 or not holes: print('-> none'); o.pop('holes', None); json.dump(o, open(f, 'w')); continue
    H = [[[round(a, 4), round(b, 4)] for a, b in map(tf, h)] for h in holes]
    ok = all(inside((sum(p[0] for p in h)/len(h), sum(p[1] for p in h)/len(h)), o['pts']) for h in H); print('centroids inside' if ok else 'CENTROIDS OUTSIDE')
    o['holes'] = H; json.dump(o, open(f, 'w'))
