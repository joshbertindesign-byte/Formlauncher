// Which pair of straight faces on the outline is each scanner "DimNN"?
// usage: node infer-dims.js PART [nScans] [outFile]
//  1. list the straight (axis-aligned) faces of the part outline (src/outlines/PART.json)
//  2. candidates for DimNN = pairs of faces facing the same way whose spacing equals the scanner's nominal
//  3. fit the outline to nScans real scans, measure every candidate (median of the edge pixels at each face), compare with the scanner's own actual
//  4. keep the candidate that tracks the scanner (smallest mean difference, then best correlation)
const fs = require('fs'), path = require('path');
const QC = require('../src/engine.js'), P = require('./png.js');
const D = 'C:/BavarianApps/terminal-data/Scanner/';
const [part, nArg, outArg] = process.argv.slice(2), nScans = +nArg || 40;
const o = JSON.parse(fs.readFileSync(path.join(__dirname, '../src/outlines', part + '.json')));
const V = o.pts, scale = o.scale, K = scale / QC.PPI;   // K = inches per drawing unit
// ---- scanner data
const scans = {}, act = {}, meta = {};
for (const f of fs.readdirSync(D)) {
  if (/^scans-.*csv$/.test(f)) for (const l of fs.readFileSync(D + f, 'utf8').split(/\r?\n/).slice(1)) { const v = l.split('","').map(s => s.replace(/"/g, '')); if (v[1] === part && v[7] && fs.existsSync(D + v[7])) scans[v[0]] = v[7]; }
  if (/^samples-.*csv$/.test(f)) for (const l of fs.readFileSync(D + f, 'utf8').split(/\r?\n/).slice(1)) {
    const v = l.split('","').map(s => s.replace(/"/g, '')); if (v[2] !== part) continue;   // rowId,scanId,part,variant,tool,ts,actual,nominal,delta,lo,hi
    (act[v[1]] = act[v[1]] || {})[v[4]] = +v[6]; meta[v[4]] = { nom: +v[7], lo: +v[9], hi: +v[10] };
  }
}
const tools = Object.keys(meta).filter(t => /^Dim/i.test(t));
// ---- faces of the outline
function inside(p) { let c = false; for (let i = 0, j = V.length - 1; i < V.length; j = i++) { const a = V[i], b = V[j]; if ((a[1] > p[1]) !== (b[1] > p[1]) && p[0] < (b[0] - a[0]) * (p[1] - a[1]) / (b[1] - a[1]) + a[0]) c = !c; } return c; }
function faces() {
  const out = [], minLen = 0.05 / K, tolPos = 0.002 / K;
  for (const ax of [0, 1]) {            // ax 0: vertical faces (x = const, runs along y); ax 1: horizontal faces
    const raw = [], u = ax, w = 1 - ax;
    for (let i = 0; i < V.length; i++) {
      const a = V[i], b = V[(i + 1) % V.length], du = b[u] - a[u], dw = b[w] - a[w];
      if (Math.abs(du) < 0.03 * Math.abs(dw) && Math.abs(dw) >= minLen * .3) raw.push({ pos: (a[u] + b[u]) / 2, lo: Math.min(a[w], b[w]), hi: Math.max(a[w], b[w]) });
    }
    raw.sort((p, q) => p.pos - q.pos);
    const merged = [];
    for (const r of raw) {
      let m = merged.find(g => Math.abs(g.pos - r.pos) < tolPos && r.lo <= g.hi + minLen * .3 && r.hi >= g.lo - minLen * .3);
      if (m) { m.pos = (m.pos * m.n + r.pos) / (m.n + 1); m.n++; m.lo = Math.min(m.lo, r.lo); m.hi = Math.max(m.hi, r.hi); } else merged.push({ ...r, n: 1 });
    }
    for (const g of merged) if (g.hi - g.lo >= minLen) {
      const mid = (g.lo + g.hi) / 2, e = 1.5 / K * 0.01, pt = [0, 0]; // 0.015 in probe
      pt[u] = g.pos + e; pt[w] = mid; const right = inside(pt);
      pt[u] = g.pos - e; const left = inside(pt);
      if (right === left) continue;
      out.push({ axis: ax, pos: g.pos, lo: g.lo, hi: g.hi, side: right ? '+' : '-' });   // '+': material on the larger-coordinate side
    }
  }
  return out;
}
const F = faces();
console.log(part, 'faces', F.length, 'scale', scale, 'K', K.toFixed(5));
// ---- candidates per Dim
const cand = {};
for (const t of tools) {
  const m = meta[t], tol = Math.max(0.006, 0.35 * (m.hi - m.lo)); cand[t] = [];
  for (let i = 0; i < F.length; i++) for (let j = i + 1; j < F.length; j++) {
    const a = F[i], b = F[j]; if (a.axis !== b.axis) continue;
    const lo = Math.max(a.lo, b.lo), hi = Math.min(a.hi, b.hi); if ((hi - lo) * K < 0.04) continue;
    const d = Math.abs(b.pos - a.pos) * K; if (Math.abs(d - m.nom) > tol) continue;
    cand[t].push({ axis: a.axis, a: { pos: a.pos, side: a.side }, b: { pos: b.pos, side: b.side }, lo, hi, d });
  }
}
// ---- fit scans, edge points in the part frame
const ids = Object.keys(scans).filter(id => act[id]).sort(), pick = [];
for (let i = 0; i < Math.min(nScans, ids.length); i++) pick.push(ids[Math.floor((i + .5) * ids.length / Math.min(nScans, ids.length))]);
function edgeLocal(blob, T) {
  const c = Math.cos(T.th), sn = Math.sin(T.th), s = T.s, bw = blob.bw, bh = blob.bh, m = blob.m, X = [], Y = [];
  for (let y = 0; y < bh; y++) for (let x = 0; x < bw; x++) if (m[y * bw + x]) {
    const e = x === 0 || y === 0 || x === bw - 1 || y === bh - 1 || !m[y * bw + x - 1] || !m[y * bw + x + 1] || !m[(y - 1) * bw + x] || !m[(y + 1) * bw + x]; if (!e) continue;
    const px = x + .5 - T.tx, py = y + .5 - T.ty; X.push((c * px + sn * py) / s); Y.push((-sn * px + c * py) / s);
  }
  return { X, Y };
}
const med = a => { if (!a.length) return NaN; a = a.slice().sort((x, y) => x - y); return a[a.length >> 1]; };
function facePos(E, ax, face, lo, hi) {   // median across the band of the face coordinate
  const win = 0.03 / K, m = (hi - lo) * .1, vals = [], U = ax ? E.Y : E.X, W = ax ? E.X : E.Y;
  for (let i = 0; i < U.length; i++) if (W[i] >= lo + m && W[i] <= hi - m && Math.abs(U[i] - face.pos) < win) vals.push(U[i]);
  return vals.length >= 15 ? med(vals) : NaN;
}
const rows = []; let warm = null, used = 0;
for (const id of pick) {
  const im = P.read(D + scans[id]), b = QC.blobFromGray(im.g, im.w, im.h); if (!b) continue;
  const T = QC.fit(V, b, warm, scale); if (T.iou < .85) continue; warm = T.th; used++;
  const E = edgeLocal(b, T), r = { id, v: {} };
  for (const t of tools) r.v[t] = cand[t].map(c => { const pa = facePos(E, c.axis, c.a, c.lo, c.hi), pb = facePos(E, c.axis, c.b, c.lo, c.hi); return Math.abs(pb - pa) * K; });
  rows.push(r);
}
console.log('scans used', used);
function corr(x, y) { const n = x.length, mx = x.reduce((a, b) => a + b, 0) / n, my = y.reduce((a, b) => a + b, 0) / n; let sxy = 0, sxx = 0, syy = 0; for (let i = 0; i < n; i++) { sxy += (x[i] - mx) * (y[i] - my); sxx += (x[i] - mx) ** 2; syy += (y[i] - my) ** 2; } return sxx && syy ? sxy / Math.sqrt(sxx * syy) : NaN; }
const result = [];
for (const t of tools.sort((a, b) => a.localeCompare(b, undefined, { numeric: true }))) {
  const ev = [];
  cand[t].forEach((c, k) => {
    const x = [], y = []; for (const r of rows) { const v = r.v[t][k], a = act[r.id][t]; if (isFinite(v) && isFinite(a)) { x.push(v); y.push(a); } }
    if (x.length < 8) return;
    const md = x.reduce((a, b, i) => a + (b - y[i]), 0) / x.length, sd = Math.sqrt(x.reduce((a, b, i) => a + (b - y[i] - md) ** 2, 0) / x.length);
    ev.push({ k, md, sd, r: corr(x, y), n: x.length, c });
  });
  ev.sort((p, q) => (Math.abs(p.md) + p.sd) - (Math.abs(q.md) + q.sd));
  const best = ev[0], m = meta[t];
  const sy = Math.sqrt(rows.reduce((a, r) => a + (act[r.id][t] - m.nom) ** 2, 0) / rows.length);
  const tie = best ? ev.filter(e => Math.abs(Math.abs(e.md) + e.sd - (Math.abs(best.md) + best.sd)) < 0.001).length : 0;
  console.log(t.padEnd(8), 'nom', String(m.nom).padEnd(6), 'cand', String(cand[t].length).padStart(3),
    best ? `best diff ${best.md >= 0 ? '+' : ''}${best.md.toFixed(4)} sd ${best.sd.toFixed(4)} r ${best.r.toFixed(2)} ${best.c.axis ? 'horiz' : 'vert'}-faces ties ${tie}` : 'no candidate', ' scanner sd about nominal', sy.toFixed(4));
  if (best) result.push({ tool: t, nom: m.nom, lo: m.lo, hi: m.hi, axis: best.c.axis, a: best.c.a, b: best.c.b, band: [best.c.lo, best.c.hi], meanDiff: +best.md.toFixed(4), sd: +best.sd.toFixed(4), r: +best.r.toFixed(3), ties: tie, candidates: cand[t].length });
}
if (outArg) fs.writeFileSync(outArg, JSON.stringify({ part, K, scansUsed: used, dims: result }));
