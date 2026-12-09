// preview.js scan.png out.png [sheet.json loopIdx scale thetaRad]  -> blob (grey) + optional loop outline (red) at given pose
const fs = require('fs'), zlib = require('zlib'), QC = require('../src/engine.js'), P = require('./png.js');
const [scan, out, sheetF, idx, sc, th] = process.argv.slice(2);
const im = P.read(scan), b = QC.blobFromGray(im.g, im.w, im.h);
const W = b.bw, H = b.bh, rgb = Buffer.alloc(W * H * 3);
for (let i = 0; i < W * H; i++) { const v = b.m[i] ? 200 : 255; rgb[i * 3] = rgb[i * 3 + 1] = rgb[i * 3 + 2] = v; }
if (sheetF) {
  const V = JSON.parse(fs.readFileSync(sheetF)).loops[+idx].pts, c0 = QC.centroid(V);
  let mx = 0, my = 0, n = 0; for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) if (b.m[y * W + x]) { mx += x; my += y; n++; } mx /= n; my /= n;
  const f = p => 1 - QC.iouPoly(b, QC.xf(V, QC.mkPose(V, c0, p[0], +sc, p[1], p[2])));
  let best = null; for (let t = 0; t < 360; t += 5) { const v = f([t * Math.PI / 180, mx, my]); if (!best || v < best.v) best = { v, th: t * Math.PI / 180 }; }
  let r = QC.nm(f, [best.th, mx, my], [.1, 4, 4], 150); r = QC.nm(f, r.x, [.02, 1, 1], 120); console.log('iou', 1 - r.f, 'theta', r.x[0]);
  const poly = QC.xf(V, QC.mkPose(V, c0, r.x[0], +sc, r.x[1], r.x[2]));
  for (let i = 0; i < poly.length; i++) { const a = poly[i], c = poly[(i + 1) % poly.length], L = Math.ceil(Math.hypot(c[0] - a[0], c[1] - a[1]) * 2) + 1; for (let k = 0; k <= L; k++) { const x = Math.round(a[0] + (c[0] - a[0]) * k / L), y = Math.round(a[1] + (c[1] - a[1]) * k / L); if (x >= 0 && y >= 0 && x < W && y < H) { rgb[(y * W + x) * 3] = 220; rgb[(y * W + x) * 3 + 1] = 0; rgb[(y * W + x) * 3 + 2] = 0; } } }
}
const raw = Buffer.alloc((W * 3 + 1) * H); for (let y = 0; y < H; y++) rgb.copy(raw, y * (W * 3 + 1) + 1, y * W * 3, (y + 1) * W * 3);
const crc = (buf) => { let t = [], c; for (let n = 0; n < 256; n++) { c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; t[n] = c >>> 0; } let r = 0xffffffff; for (const x of buf) r = t[(r ^ x) & 255] ^ (r >>> 8); return (r ^ 0xffffffff) >>> 0; };
const ch = (t, d) => { const l = Buffer.alloc(4); l.writeUInt32BE(d.length); const tb = Buffer.concat([Buffer.from(t), d]); const cr = Buffer.alloc(4); cr.writeUInt32BE(crc(tb)); return Buffer.concat([l, tb, cr]); };
const ih = Buffer.alloc(13); ih.writeUInt32BE(W, 0); ih.writeUInt32BE(H, 4); ih[8] = 8; ih[9] = 2;
fs.writeFileSync(out, Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), ch('IHDR', ih), ch('IDAT', zlib.deflateSync(raw)), ch('IEND', Buffer.alloc(0))])); console.log('blob', W, H);
