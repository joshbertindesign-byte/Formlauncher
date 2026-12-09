"""Read the vector drawing from a (CAD-plotted) PDF and return closed loops (candidate part outlines).
usage: python -I pdfloops.py sheet.pdf out.json
Loops are found by joining stroked line/curve segments that share end points."""
import re, zlib, json, sys, math, collections

def streams(d):
    out = []
    for m in re.finditer(rb'stream\r?\n', d):
        e = d.find(b'endstream', m.end())
        try: s = zlib.decompress(d[m.end():e])
        except Exception: continue
        if len(s) > 200 and b'\x00' not in s[:2000]: out.append(s)
    return out

def mul(a, b):  # a then b : point -> a -> b  (PDF: new = m x ctm)
    return (a[0]*b[0]+a[1]*b[2], a[0]*b[1]+a[1]*b[3], a[2]*b[0]+a[3]*b[2], a[2]*b[1]+a[3]*b[3], a[4]*b[0]+a[5]*b[2]+b[4], a[4]*b[1]+a[5]*b[3]+b[5])

def hexcol(v):
    return '%02x%02x%02x' % tuple(max(0, min(255, int(round(x*255)))) for x in v)

def parse(text):
    tok = re.findall(r'\[[^\]]*\]|/\S+|[^\s\[\]/]+', text)
    ctm = (1, 0, 0, 1, 0, 0); stack = []; st = {'col': '000000', 'w': 1.0, 'fcol': '000000'}
    st_stack = []; args = []; cur = None; start = None; subs = []; segs = []; fills = []
    def tp(x, y): return (ctm[0]*x+ctm[2]*y+ctm[4], ctm[1]*x+ctm[3]*y+ctm[5])
    def paint(stroke):
        nonlocal subs
        if stroke:
            for sp, closed in subs:
                for i in range(len(sp)-1): segs.append((sp[i][0], sp[i][1], sp[i+1][0], sp[i+1][1], st['col'], st['w']*math.sqrt(abs(ctm[0]*ctm[3]-ctm[1]*ctm[2]))))
                if closed and len(sp) > 2: segs.append((sp[-1][0], sp[-1][1], sp[0][0], sp[0][1], st['col'], st['w']))
        subs = []
    for t in tok:
        if re.match(r'^[-+]?\.?\d', t) or re.match(r'^[-+]\.\d', t):
            try: args.append(float(t))
            except ValueError: args = []
            continue
        if t[0] in '[/': args.append(t); continue
        op = t
        try:
            if op == 'q': stack.append(ctm); st_stack.append(dict(st))
            elif op == 'Q':
                if stack: ctm = stack.pop(); st = st_stack.pop()
            elif op == 'cm': ctm = mul(tuple(args[-6:]), ctm)
            elif op == 'w': st['w'] = args[-1]
            elif op == 'RG': st['col'] = hexcol(args[-3:])
            elif op == 'G': st['col'] = hexcol(args[-1:]*3)
            elif op == 'rg': st['fcol'] = hexcol(args[-3:])
            elif op == 'g': st['fcol'] = hexcol(args[-1:]*3)
            elif op == 'K':
                c, m, y, k = args[-4:]; st['col'] = hexcol(((1-c)*(1-k), (1-m)*(1-k), (1-y)*(1-k)))
            elif op in ('SC', 'SCN'):
                nums = [a for a in args if not isinstance(a, str)]
                if len(nums) == 3: st['col'] = hexcol(nums)
                elif len(nums) == 1: st['col'] = hexcol(nums*3)
            elif op == 'm':
                cur = tp(args[-2], args[-1]); start = cur; subs.append(([cur], False))
            elif op == 'l':
                cur = tp(args[-2], args[-1]); subs[-1][0].append(cur)
            elif op in ('c', 'v', 'y'):
                if op == 'c': a = args[-6:]
                elif op == 'v': a = [None, None] + args[-4:]
                else: a = args[-4:] + [args[-2], args[-1]]
                p0 = cur
                p1 = p0 if a[0] is None else tp(a[0], a[1]); p2 = tp(a[2], a[3]); p3 = tp(a[4], a[5])
                if op == 'y': p2 = p3
                for k in range(1, 9):
                    u = k/8; x = (1-u)**3*p0[0]+3*(1-u)**2*u*p1[0]+3*(1-u)*u*u*p2[0]+u**3*p3[0]; y = (1-u)**3*p0[1]+3*(1-u)**2*u*p1[1]+3*(1-u)*u*u*p2[1]+u**3*p3[1]
                    subs[-1][0].append((x, y))
                cur = p3
            elif op == 'h':
                if subs: subs[-1] = (subs[-1][0], True)
            elif op == 're':
                x, y, w, h = args[-4:]
                sp = [tp(x, y), tp(x+w, y), tp(x+w, y+h), tp(x, y+h)]; subs.append((sp, True))
            elif op in ('S', 's', 'B', 'B*', 'b', 'b*'):
                if op in ('s', 'b', 'b*') and subs: subs[-1] = (subs[-1][0], True)
                if op in ('B', 'B*', 'b', 'b*'):
                    for sp, closed in subs:
                        if len(sp) >= 8: fills.append((sp, st['fcol']))
                paint(True)
            elif op in ('f', 'F', 'f*'):
                for sp, closed in subs:
                    if len(sp) >= 8: fills.append((sp, st['fcol']))
                subs = []
            elif op == 'n': subs = []
        except (IndexError, TypeError):
            pass
        args = []
    return segs, fills

def loops(segs, tol=0.03):
    key = lambda x, y: (round(x/tol), round(y/tol))
    pts = {}; adj = collections.defaultdict(list)
    for i, (x1, y1, x2, y2, c, w) in enumerate(segs):
        a = key(x1, y1); b = key(x2, y2)
        if a == b: continue
        pts.setdefault(a, (x1, y1)); pts.setdefault(b, (x2, y2))
        adj[a].append((b, i)); adj[b].append((a, i))
    seen = set(); out = []
    for s in list(adj):
        if s in seen: continue
        comp = []; stk = [s]; seen.add(s)
        while stk:
            n = stk.pop(); comp.append(n)
            for m, _ in adj[n]:
                if m not in seen: seen.add(m); stk.append(m)
        if len(comp) < 8 or any(len(adj[n]) != 2 for n in comp): continue
        # walk the cycle
        cyc = [comp[0]]; prev = None; n = comp[0]
        while True:
            nxt = [m for m, _ in adj[n] if m != prev] or [adj[n][0][0]]
            m = nxt[0]
            if m == comp[0] or len(cyc) > len(comp): break
            cyc.append(m); prev, n = n, m
        if len(cyc) < len(comp) * 0.98: continue
        poly = [pts[k] for k in cyc]
        A = sum(poly[i][0]*poly[(i+1) % len(poly)][1] - poly[(i+1) % len(poly)][0]*poly[i][1] for i in range(len(poly)))/2
        cols = collections.Counter(segs[i][4] for k in cyc for _, i in adj[k]).most_common(1)[0][0]
        xs = [p[0] for p in poly]; ys = [p[1] for p in poly]
        out.append({'color': cols, 'area': abs(A), 'n': len(poly), 'bbox': [min(xs), min(ys), max(xs), max(ys)], 'pts': [[round(x, 4), round(y, 4)] for x, y in poly]})
    out.sort(key=lambda l: -l['area'])
    return out

if __name__ == '__main__':
    d = open(sys.argv[1], 'rb').read()
    text = ''.join(s.decode('latin1') for s in streams(d))
    segs, fills = parse(text)
    L = loops(segs); seenk = {(round(l['area'], 1), l['n']) for l in L}
    for col in {sg[4] for sg in segs}:
        for l in loops([sg for sg in segs if sg[4] == col]):
            k = (round(l['area'], 1), l['n'])
            if k not in seenk: seenk.add(k); L.append(l)
    for sp, col in fills:
        A = sum(sp[i][0]*sp[(i+1) % len(sp)][1] - sp[(i+1) % len(sp)][0]*sp[i][1] for i in range(len(sp)))/2
        xs = [p[0] for p in sp]; ys = [p[1] for p in sp]
        L.append({'color': col, 'src': 'fill', 'area': abs(A), 'n': len(sp), 'bbox': [min(xs), min(ys), max(xs), max(ys)], 'pts': [[round(x, 4), round(y, 4)] for x, y in sp]})
    L.sort(key=lambda l: -l['area'])
    json.dump({'nseg': len(segs), 'loops': L, 'segs': [[round(v, 3) if isinstance(v, float) else v for v in s] for s in segs]}, open(sys.argv[2], 'w'))
    print(len(segs), 'segments,', len(L), 'closed loops')
    for l in L[:12]: print(l['color'], 'area %.1f' % l['area'], 'n', l['n'], 'bbox', [round(v, 1) for v in l['bbox']])
