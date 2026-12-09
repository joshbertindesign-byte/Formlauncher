// Which closed loop on a spec sheet is the part outline?  Fits every plausible loop to a few real scans of that part.
// usage: node fitcand.js sheet.json PART [nScans]   (sheet.json from pdfloops.py)
const fs = require('fs'), path = require('path');
const QC = require('../src/engine.js'), P = require('./png.js');
const D = 'C:/BavarianApps/terminal-data/Scanner/';
const [sheetFile, part, nScansArg, outDir] = process.argv.slice(2), nScans = +nScansArg || 4;
const sheet = JSON.parse(fs.readFileSync(sheetFile));
// scans of the part
const scans = {};
for (const f of fs.readdirSync(D)) if (/^scans-.*csv$/.test(f)) for (const l of fs.readFileSync(D + f, 'utf8').split(/\r?\n/).slice(1)) { const v = l.split('","').map(s => s.replace(/"/g, '')); if (v[1] === part && v[7] && fs.existsSync(D + v[7])) scans[v[0]] = v[7]; }
const ids = Object.keys(scans).sort(), pick = []; for (let i = 0; i < nScans; i++) pick.push(scans[ids[Math.floor((i + .5) * ids.length / nScans)]]);
console.log(part, ids.length, 'scans with pictures; using', pick.length);
function fillHoles(b) { // blob with holes filled
  const w = b.bw, h = b.bh, bg = new Uint8Array(w * h), st = [];
  const push = i => { if (!b.m[i] && !bg[i]) { bg[i] = 1; st.push(i); } };
  for (let x = 0; x < w; x++) { push(x); push((h - 1) * w + x); } for (let y = 0; y < h; y++) { push(y * w); push(y * w + w - 1); }
  while (st.length) { const q = st.pop(), x = q % w, y = (q / w) | 0; if (x > 0) push(q - 1); if (x < w - 1) push(q + 1); if (y > 0) push(q - w); if (y < h - 1) push(q + w); }
  const m = new Uint8Array(w * h); let a = 0; for (let i = 0; i < w * h; i++) { m[i] = bg[i] ? 0 : 1; a += m[i]; }
  return QC.withPrefix({ m, bw: w, bh: h, area: a, x0: b.x0, y0: b.y0 });
}
function desc(area, per, mu20, mu02, mu11) { const t = Math.sqrt(((mu20 - mu02) / 2) ** 2 + mu11 ** 2), l1 = (mu20 + mu02) / 2 + t, l2 = (mu20 + mu02) / 2 - t; return { ecc: Math.log(l1 / Math.max(l2, 1e-9)), comp: Math.log(per * per / (4 * Math.PI * area)) }; }
function polyDesc(p) { let A = 0, cx = 0, cy = 0, per = 0, n = p.length; for (let i = 0; i < n; i++) { const [a, b] = p[i], [c, d] = p[(i + 1) % n], k = a * d - c * b; A += k; cx += (a + c) * k; cy += (b + d) * k; per += Math.hypot(c - a, d - b); } A /= 2; cx /= 6 * A; cy /= 6 * A; let m20 = 0, m02 = 0, m11 = 0;
  for (let i = 0; i < n; i++) { const [a, b] = p[i], [c, d] = p[(i + 1) % n], k = a * d - c * b; const x0 = a - cx, y0 = b - cy, x1 = c - cx, y1 = d - cy; m20 += k * (x0 * x0 + x0 * x1 + x1 * x1); m02 += k * (y0 * y0 + y0 * y1 + y1 * y1); m11 += k * (x0 * y1 + 2 * x0 * y0 + 2 * x1 * y1 + x1 * y0); } return { area: Math.abs(A), per, ...desc(Math.abs(A), per, Math.abs(m20 / 12 / A), Math.abs(m02 / 12 / A), m11 / 24 / A) }; }
function blobDesc(b) { let n = 0, sx = 0, sy = 0, per = 0; for (let y = 0; y < b.bh; y++) for (let x = 0; x < b.bw; x++) if (b.m[y * b.bw + x]) { n++; sx += x; sy += y; const e = x === 0 || y === 0 || x === b.bw - 1 || y === b.bh - 1 || !b.m[y * b.bw + x - 1] || !b.m[y * b.bw + x + 1] || !b.m[(y - 1) * b.bw + x] || !b.m[(y + 1) * b.bw + x]; if (e) per++; }
  const cx = sx / n, cy = sy / n; let m20 = 0, m02 = 0, m11 = 0; for (let y = 0; y < b.bh; y++) for (let x = 0; x < b.bw; x++) if (b.m[y * b.bw + x]) { m20 += (x - cx) ** 2; m02 += (y - cy) ** 2; m11 += (x - cx) * (y - cy); } return { area: n, cx, cy, per, ...desc(n, per * 1.1, m20 / n, m02 / n, m11 / n) }; }
// candidate loops
const cands = sheet.loops.filter(l => l.n >= 12 && l.area > (sheet.minArea || 15)).map((l, i) => ({ i, l, d: polyDesc(l.pts) }));
console.log(cands.length, 'candidate loops');
const results = {}, agg = {};
for (const file of pick) {
  const im = P.read(D + file), raw = QC.blobFromGray(im.g, im.w, im.h); if (!raw) continue; const b = fillHoles(raw), bd = blobDesc(b);
  const ranked = cands.map(c => ({ c, dist: Math.abs(c.d.ecc - bd.ecc) + .5 * Math.abs(c.d.comp - bd.comp) })).sort((a, b2) => a.dist - b2.dist).slice(0, 10);
  const out = [];
  for (const { c } of ranked) for (const mir of [0, 1]) {
    const V = mir ? c.l.pts.map(p => [-p[0], p[1]]) : c.l.pts, c0 = QC.centroid(V), s0 = Math.sqrt(b.area / c.d.area);
    const f = p => 1 - QC.iouPoly(b, QC.xf(V, QC.mkPose(V, c0, p[0], p[1], p[2], p[3])));
    let best = null;
    for (let t = 0; t < 360; t += 10) { const th = t * Math.PI / 180, v = f([th, s0, bd.cx, bd.cy]); if (!best || v < best.v) best = { v, th }; }
    let r = QC.nm(f, [best.th, s0, bd.cx, bd.cy], [.1, s0 * .03, 4, 4], 120); r = QC.nm(f, r.x, [.02, s0 * .005, 1, 1], 100);
    out.push({ mir, idx: c.i, iou: 1 - r.f, s: r.x[1], th: r.x[0], n: c.l.n, area: c.l.area, col: c.l.color, src: c.l.src || 'stroke' });
  }
  for (const o of out) { const k = o.idx + (o.mir ? 'm' : ''); (agg[k] = agg[k] || { idx: o.idx, mir: o.mir, ious: [], ss: [], ths: [] }); agg[k].ious.push(o.iou); agg[k].ss.push(o.s); agg[k].ths.push(o.th); }
  out.sort((a, b2) => b2.iou - a.iou); results[file] = out.slice(0, 3);
  console.log(file, '->', out.slice(0, 3).map(o => `#${o.idx}${o.mir ? 'm' : ''} iou ${o.iou.toFixed(3)} s ${o.s.toFixed(3)} (${o.col},${o.src},n${o.n})`).join(' | '));
}

const med = a => { const b = a.slice().sort((x, y) => x - y); return b[b.length >> 1]; };
const rank = Object.values(agg).filter(a => a.ious.length >= Math.min(2, pick.length)).map(a => ({ ...a, m: a.ious.reduce((x, y) => x + y, 0) / a.ious.length })).sort((a, b) => b.m - a.m);
const best = rank[0]; console.log('BEST', best ? `#${best.idx}${best.mir ? 'm' : ''} mean iou ${best.m.toFixed(3)} scale ${med(best.ss).toFixed(3)} (second ${rank[1] ? rank[1].m.toFixed(3) : '-'})` : 'none');
if (best && outDir) {
  const l = sheet.loops[best.idx], pts = best.mir ? l.pts.map(p => [-p[0], p[1]]) : l.pts;
  fs.writeFileSync(path.join(outDir, part + '.json'), JSON.stringify({ part, sheet: path.basename(sheetFile), loop: best.idx, mirrored: !!best.mir, scale: +med(best.ss).toFixed(4), meanIou: +best.m.toFixed(3), scans: pick, pts: pts.map(p => [+p[0].toFixed(3), +p[1].toFixed(3)]) }));
}
