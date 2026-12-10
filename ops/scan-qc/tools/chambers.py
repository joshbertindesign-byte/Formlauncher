# Finds the hollow chambers of a profile drawn as loose lines (DXF), even when the chamber outlines have small gaps.
#   python chambers.py file.dxf out.json x0 y0 x1 y1 [gap]     (box = the profile's bounding box in drawing units; gap = largest gap to close, default 1.2% of the profile size)
# Draws the lines on a raster, thickens them to close the gaps, finds the enclosed regions that are not the wall material,
# and writes {'loops': [outline, chamber, chamber, ...]} (same shape tools/pdfloops.py writes, so tools/addholes.py can use it).
import sys, json, math, collections
import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))   # dxf.py and dxfloops.py sit next to this file
import dxfloops as D, dxf
fn, out = sys.argv[1], sys.argv[2]; x0, y0, x1, y1 = [float(v) for v in sys.argv[3:7]]
P = [q for q in D.prims(fn) if all(x0 <= a <= x1 and y0 <= b <= y1 for a, b in q[1])]
size = max(x1 - x0, y1 - y0); gap = float(sys.argv[7]) if len(sys.argv) > 7 else size * .012
PXN = 1100; sc = PXN / size; r = max(2, int(round(gap * sc / 2))); M = r + 6
W = int((x1 - x0) * sc) + 2 * M + 1; H = int((y1 - y0) * sc) + 2 * M + 1
ln = bytearray(W * H)
def P2(a, b): return (M + (a - x0) * sc, M + (y1 - b) * sc)
for _, l, _ in P:
    for (a, b), (c, d) in zip(l, l[1:]):
        px, py = P2(a, b); qx, qy = P2(c, d); n = int(max(abs(qx - px), abs(qy - py))) + 1
        for k in range(n + 1):
            x = int(px + (qx - px) * k / n); y = int(py + (qy - py) * k / n)
            if 0 <= x < W and 0 <= y < H: ln[y * W + x] = 1
def dil(m, rr, disc=True):  # grow a mask by rr pixels (octagon-like: alternate cross and square steps)
    m = bytearray(m)
    for it in range(rr):
        o = bytearray(m); sq = (it % 2 == 1) or not disc
        for y in range(1, H - 1):
            base = y * W
            for x in range(1, W - 1):
                i = base + x
                if m[i]: continue
                if m[i - 1] or m[i + 1] or m[i - W] or m[i + W] or (sq and (m[i - W - 1] or m[i - W + 1] or m[i + W - 1] or m[i + W + 1])): o[i] = 1
        m = o
    return m
thick = dil(ln, r)
comp = [0] * (W * H); ncomp = 0; areas = {}
def fill(seed, cid):
    st = [seed]; comp[seed] = cid; n = 0
    while st:
        q = st.pop(); n += 1; y, x = divmod(q, W)
        for nb in ((q - 1) if x > 0 else -1, (q + 1) if x < W - 1 else -1, (q - W) if y > 0 else -1, (q + W) if y < H - 1 else -1):
            if nb >= 0 and not thick[nb] and not comp[nb]: comp[nb] = cid; st.append(nb)
    return n
ncomp = 1; areas[1] = fill(0, 1)   # outside
for i in range(W * H):
    if not thick[i] and not comp[i]: ncomp += 1; areas[ncomp] = fill(i, ncomp)
# the wall material is the bounded region next to the outside: any region within a few pixels of the outside
outside = bytearray(1 if c == 1 else 0 for c in comp); near = dil(outside, 2 * r + 3, False)
mat = set(); 
for i in range(W * H):
    if near[i] and comp[i] > 1: mat.add(comp[i])
minA = (0.004 * size * size) * sc * sc / (size * size) * (size * size) if False else (0.0015 * (size * sc) ** 2)
chs = [c for c in range(2, ncomp + 1) if c not in mat and areas[c] > minA]
print('regions', ncomp - 1, 'material regions', len(mat), 'chambers', len(chs), 'r', r, 'px/unit', round(sc, 2))
def trace(mask):  # boundary loops of a binary mask (pixel-edge chaining), returns [[(x,y)...]]
    nxt = collections.defaultdict(list)
    for y in range(H):
        for x in range(W):
            if not mask[y * W + x]: continue
            if y == 0 or not mask[(y - 1) * W + x]: nxt[(x, y)].append((x + 1, y))
            if x == W - 1 or not mask[y * W + x + 1]: nxt[(x + 1, y)].append((x + 1, y + 1))
            if y == H - 1 or not mask[(y + 1) * W + x]: nxt[(x + 1, y + 1)].append((x, y + 1))
            if x == 0 or not mask[y * W + x - 1]: nxt[(x, y + 1)].append((x, y))
    loops = []
    while nxt:
        s = next(iter(nxt)); cur = s; pts = [cur]
        while True:
            lst = nxt.get(cur)
            if not lst: break
            n = lst.pop();
            if not lst: del nxt[cur]
            cur = n
            if cur == s: break
            pts.append(cur)
        loops.append(pts)
    return loops
def simp(pts, eps):  # Douglas-Peucker on a closed loop
    def dp(a, b):
        if b <= a + 1: return [pts[a]]
        (ax, ay), (bx, by) = pts[a], pts[b]; dx, dy = bx - ax, by - ay; L = math.hypot(dx, dy) or 1e-9
        mi, md = -1, 0
        for i in range(a + 1, b):
            d = abs((pts[i][0] - ax) * dy - (pts[i][1] - ay) * dx) / L
            if d > md: md, mi = d, i
        return dp(a, mi) + dp(mi, b) if md > eps else [pts[a]]
    h = len(pts) // 2; return dp(0, h) + dp(h, len(pts) - 1) + [pts[-1]]
def area(p): return abs(sum(p[i][0] * p[(i + 1) % len(p)][1] - p[(i + 1) % len(p)][0] * p[i][1] for i in range(len(p)))) / 2
res = []
# outline: the chained outer loop of the drawing itself (exact), if it closes
L, n = D.loops(P); L.sort(key=lambda l: -dxf.area(l))
if L: res.append([[round(a, 5), round(b, 5)] for a, b in L[0]])
for c in chs:
    m = dil(bytearray(1 if v == c else 0 for v in comp), r)   # give back the thickness the lines took
    tl = [t for t in trace(m) if len(t) > 8]; tl.sort(key=lambda t: -area(t))
    if not tl: continue
    t = simp(tl[0], 0.8)
    res.append([[round(x0 + (px - M) / sc, 5), round(y1 - (py - M) / sc, 5)] for px, py in t])
json.dump({'loops': [{'area': dxf.area(l), 'n': len(l), 'pts': l} for l in res]}, open(out, 'w'))
print('wrote', len(res), 'loops (1 outline + chambers); areas', [round(dxf.area(l), 4) for l in res])
