/* ScanQC analysis engine. Pure functions, no DOM: runs in the browser and in Node (for tests).
   Input: 8-bit grey picture (the scanner's cropped PNG) + the part outline from the drawing.
   Output: fitted pose, our own measurements, a coverage grid in the part's frame, edge deviations. */
var QC = (function () {
  'use strict';
  var PX_PER_UNIT = 6.15;      // fixed scale: 600 dpi scan, drawing units (~98 per inch)
  var PPI = 600;
  var K = PX_PER_UNIT / PPI;   // drawing unit -> inch
  // coverage grid in the part's frame (drawing units)
  var GRID = { x0: -67, x1: 41, y0: -30, y1: 16, cell: 0.25 };
  GRID.nx = Math.round((GRID.x1 - GRID.x0) / GRID.cell);
  GRID.ny = Math.round((GRID.y1 - GRID.y0) / GRID.cell);

  // ---- largest bright blob -> {m,bw,bh,x0,y0,area,rowP}
  function blobFromGray(g, w, h) {
    var N = w * h, m = new Uint8Array(N), i;
    for (i = 0; i < N; i++) m[i] = g[i] > 128 ? 1 : 0;
    var st = [], best = null, s, q, x, y, r, n, x0, y0, x1, y1;
    for (s = 0; s < N; s++) {
      if (m[s] !== 1) continue;
      n = 0; x0 = w; y0 = h; x1 = 0; y1 = 0; st.length = 0; st.push(s); m[s] = 2;
      while (st.length) {
        q = st.pop(); n++; x = q % w; y = (q / w) | 0;
        if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
        if (x > 0 && m[q - 1] === 1) { m[q - 1] = 2; st.push(q - 1); }
        if (x < w - 1 && m[q + 1] === 1) { m[q + 1] = 2; st.push(q + 1); }
        if (y > 0 && m[q - w] === 1) { m[q - w] = 2; st.push(q - w); }
        if (y < h - 1 && m[q + w] === 1) { m[q + w] = 2; st.push(q + w); }
      }
      if (!best || n > best.n) best = { seed: s, n: n, x0: x0, y0: y0, x1: x1, y1: y1 };
    }
    if (!best || best.n < 2000) return null;
    var bw = best.x1 - best.x0 + 1, bh = best.y1 - best.y0 + 1, mm = new Uint8Array(bw * bh);
    st.length = 0; st.push(best.seed); m[best.seed] = 3;
    while (st.length) {
      q = st.pop(); x = q % w; y = (q / w) | 0; mm[(y - best.y0) * bw + (x - best.x0)] = 1;
      if (x > 0 && m[q - 1] === 2) { m[q - 1] = 3; st.push(q - 1); }
      if (x < w - 1 && m[q + 1] === 2) { m[q + 1] = 3; st.push(q + 1); }
      if (y > 0 && m[q - w] === 2) { m[q - w] = 3; st.push(q - w); }
      if (y < h - 1 && m[q + w] === 2) { m[q + w] = 3; st.push(q + w); }
    }
    // fill the chambers of hollow profiles: we compare silhouettes
    var bg = new Uint8Array(bw * bh), a = 0, qq; st.length = 0;
    function pushbg(k) { if (!mm[k] && !bg[k]) { bg[k] = 1; st.push(k); } }
    for (x = 0; x < bw; x++) { pushbg(x); pushbg((bh - 1) * bw + x); } for (y = 0; y < bh; y++) { pushbg(y * bw); pushbg(y * bw + bw - 1); }
    while (st.length) { qq = st.pop(); x = qq % bw; y = (qq / bw) | 0; if (x > 0) pushbg(qq - 1); if (x < bw - 1) pushbg(qq + 1); if (y > 0) pushbg(qq - bw); if (y < bh - 1) pushbg(qq + bw); }
    var raw = new Uint8Array(mm); for (qq = 0; qq < bw * bh; qq++) { mm[qq] = bg[qq] ? 0 : 1; a += mm[qq]; }
    return withPrefix({ raw: raw, m: mm, bw: bw, bh: bh, x0: best.x0, y0: best.y0, area: a, W: w, H: h });
  }
  function withPrefix(b) { // row prefix sums make the overlap with a polygon cheap to count
    var P = new Int32Array(b.bh * (b.bw + 1)), x, y, a;
    for (y = 0; y < b.bh; y++) { a = 0; for (x = 0; x < b.bw; x++) { P[y * (b.bw + 1) + x] = a; a += b.m[y * b.bw + x]; } P[y * (b.bw + 1) + b.bw] = a; }
    b.P = P; return b;
  }

  // ---- outline helpers
  function centroid(V) {
    var A = 0, cx = 0, cy = 0, i, n = V.length;
    for (i = 0; i < n; i++) { var a = V[i][0], b = V[i][1], c = V[(i + 1) % n][0], d = V[(i + 1) % n][1], k = a * d - c * b; A += k; cx += (a + c) * k; cy += (b + d) * k; }
    A /= 2; return [cx / (6 * A), cy / (6 * A)];
  }
  function mkPose(V, c0, th, s, px, py) {
    var c = Math.cos(th), sn = Math.sin(th);
    return { th: th, s: s, tx: px - (c * c0[0] * s - sn * c0[1] * s), ty: py - (sn * c0[0] * s + c * c0[1] * s) };
  }
  function xf(V, T) {
    var c = Math.cos(T.th), s = Math.sin(T.th), o = new Array(V.length), i;
    for (i = 0; i < V.length; i++) { var x = V[i][0] * T.s, y = V[i][1] * T.s; o[i] = [c * x - s * y + T.tx, s * x + c * y + T.ty]; }
    return o;
  }
  // overlap of polygon (even-odd, pixel centres) with blob, counted from spans
  function iouPoly(blob, poly) {
    var bw = blob.bw, bh = blob.bh, n = poly.length, i, y, minY = 1e9, maxY = -1e9;
    for (i = 0; i < n; i++) { if (poly[i][1] < minY) minY = poly[i][1]; if (poly[i][1] > maxY) maxY = poly[i][1]; }
    var y0 = Math.max(0, Math.floor(minY - 1)), y1 = Math.min(bh - 1, Math.ceil(maxY + 1)), inter = 0, area = 0, xs = [];
    for (y = y0; y <= y1; y++) {
      var yc = y + .5; xs.length = 0;
      for (i = 0; i < n; i++) {
        var A = poly[i], B = poly[(i + 1) % n];
        if ((A[1] <= yc) !== (B[1] <= yc)) xs.push(A[0] + (yc - A[1]) / (B[1] - A[1]) * (B[0] - A[0]));
      }
      xs.sort(function (a, b) { return a - b; });
      for (var k = 0; k + 1 < xs.length; k += 2) {
        var a = Math.ceil(xs[k] - .5), b = Math.floor(xs[k + 1] - .5);
        if (a < 0) a = 0; if (b > bw - 1) b = bw - 1;
        if (b >= a) { area += b - a + 1; inter += blob.P[y * (bw + 1) + b + 1] - blob.P[y * (bw + 1) + a]; }
      }
    }
    var u = area + blob.area - inter;
    return u ? inter / u : 0;
  }

  // ---- Nelder-Mead
  function nm(f, x0, step, it) {
    var n = x0.length, S = [x0.slice()], i, j, k, p;
    for (i = 0; i < n; i++) { p = x0.slice(); p[i] += step[i]; S.push(p); }
    var Fv = S.map(f);
    for (k = 0; k < it; k++) {
      var o = Fv.map(function (_, ix) { return ix; }).sort(function (a, b) { return Fv[a] - Fv[b]; });
      S = o.map(function (ix) { return S[ix]; }); Fv = o.map(function (ix) { return Fv[ix]; });
      var c = new Array(n).fill(0);
      for (i = 0; i < n; i++) for (j = 0; j < n; j++) c[j] += S[i][j] / n;
      var xr = c.map(function (v, jj) { return v + (v - S[n][jj]); }), fr = f(xr);
      if (fr < Fv[0]) {
        var xe = c.map(function (v, jj) { return v + 2 * (v - S[n][jj]); }), fe = f(xe);
        if (fe < fr) { S[n] = xe; Fv[n] = fe; } else { S[n] = xr; Fv[n] = fr; }
      } else if (fr < Fv[n - 1]) { S[n] = xr; Fv[n] = fr; }
      else {
        var xc = c.map(function (v, jj) { return v + .5 * (S[n][jj] - v); }), fc = f(xc);
        if (fc < Fv[n]) { S[n] = xc; Fv[n] = fc; }
        else { for (i = 1; i <= n; i++) { S[i] = S[i].map(function (v, jj) { return S[0][jj] + .5 * (v - S[0][jj]); }); Fv[i] = f(S[i]); } }
      }
    }
    var b = Fv.indexOf(Math.min.apply(null, Fv));
    return { x: S[b], f: Fv[b] };
  }

  // ---- fit the outline to the blob (fixed scale; orientation swept when unknown)
  function fit(V, blob, th0, scale) {
    scale = scale || PX_PER_UNIT;
    var c0 = centroid(V), mx = 0, my = 0, n = 0, x, y;
    for (y = 0; y < blob.bh; y++) for (x = 0; x < blob.bw; x++) if (blob.m[y * blob.bw + x]) { mx += x; my += y; n++; }
    mx /= n; my /= n;
    var f = function (p) { return 1 - iouPoly(blob, xf(V, mkPose(V, c0, p[0], scale, p[1], p[2]))); };
    function run(t0) { var r = nm(f, [t0, mx, my], [.05, 4, 4], 150), r2 = nm(f, r.x, [.01, 1, 1], 130); return { iou: 1 - r2.f, th: r2.x[0], px: r2.x[1], py: r2.x[2] }; }
    var a;
    if (th0 == null) { // unknown orientation: coarse sweep, then refine the best three
      var cand = [], t; for (t = 0; t < 360; t += 10) cand.push({ t: t * Math.PI / 180, v: f([t * Math.PI / 180, mx, my]) });
      cand.sort(function (p, q) { return p.v - q.v; }); a = null;
      for (var i = 0; i < 3; i++) { var r = run(cand[i].t); if (!a || r.iou > a.iou) a = r; }
    } else { a = run(th0); if (a.iou < .85) { var b2 = run(th0 + Math.PI); if (b2.iou > a.iou) a = b2; } }
    var T = mkPose(V, c0, a.th, scale, a.px, a.py);
    return { iou: a.iou, th: T.th, s: T.s, tx: T.tx, ty: T.ty };
  }

  // ---- blob pixels -> part frame
  function localPoints(blob, T) {
    var c = Math.cos(T.th), sn = Math.sin(T.th), s = T.s, X = new Float32Array(blob.area), Y = new Float32Array(blob.area), k = 0, x, y;
    for (y = 0; y < blob.bh; y++) for (x = 0; x < blob.bw; x++) if (blob.m[y * blob.bw + x]) {
      var px = x + .5 - T.tx, py = y + .5 - T.ty; X[k] = (c * px + sn * py) / s; Y[k] = (-sn * px + c * py) / s; k++;
    }
    return { X: X.subarray(0, k), Y: Y.subarray(0, k), n: k };
  }
  function mean(a) { var s = 0, i; for (i = 0; i < a.length; i++) s += a[i]; return s / a.length; }
  function med(a) { if (!a.length) return NaN; a = a.slice().sort(function (x, y) { return x - y; }); return a[a.length >> 1]; }
  function mx(a) { var m = -1e9, i; for (i = 0; i < a.length; i++) if (a[i] > m) m = a[i]; return a.length ? m : NaN; }
  function mn(a) { var m = 1e9, i; for (i = 0; i < a.length; i++) if (a[i] < m) m = a[i]; return a.length ? m : NaN; }

  // ---- our own measurements (V819 definitions; in drawing units, multiply by K for inches)
  function features(P) {
    var G = .5, rows = {}, cols = {}, i, X = P.X, Y = P.Y, n = P.n, kx, ky;
    for (i = 0; i < n; i++) {
      var x = X[i], y = Y[i]; ky = Math.round(y / G); kx = Math.round(x / G);
      var r = rows[ky]; if (!r) { r = rows[ky] = [1e9, -1e9]; } if (x < r[0]) r[0] = x; if (x > r[1]) r[1] = x;
      var c = cols[kx]; if (!c) { c = cols[kx] = [1e9, -1e9]; } if (y < c[0]) c[0] = y; if (y > c[1]) c[1] = y;
    }
    function rowsIn(a, b, f) { var o = [], k; for (k in rows) { var yy = (+k) * G; if (yy >= a && yy <= b) o.push(f(rows[k])); } return o; }
    function colsIn(a, b, f) { var o = [], k; for (k in cols) { var xx = (+k) * G; if (xx >= a && xx <= b) o.push(f(cols[k])); } return o; }
    var lo = function (v) { return v[0]; }, hi = function (v) { return v[1]; };
    var F = {};
    F.XL_med = med(rowsIn(-20, 5, lo)); F.XL_min = mn(rowsIn(-24, 8, lo));
    F.XS = med(rowsIn(5.4, 7.6, hi));
    F.XH_max = mx(rowsIn(-23.4, -18.6, hi));
    F.XT_max = mx(rowsIn(-14, 0, hi));
    F.YTop = med(colsIn(-50, -5, hi));
    F.YBot_min = mn(colsIn(-60, -44, lo));
    F.YArmLow = mn(colsIn(20, 40, lo));
    // Dim06: distance from the fitted top-face line to the lowest arm point
    var xs = [], ys = [], k;
    for (k in cols) { var xx = (+k) * G; if (xx >= -50 && xx <= -5) { xs.push(xx); ys.push(cols[k][1]); } }
    var nn = xs.length, mxm = mean(xs), mym = mean(ys), sxy = 0, sxx = 0;
    for (i = 0; i < nn; i++) { sxy += (xs[i] - mxm) * (ys[i] - mym); sxx += (xs[i] - mxm) * (xs[i] - mxm); }
    var m = sxy / sxx, c0 = mym - m * mxm, yl = 1e9;
    for (i = 0; i < n; i++) if (X[i] > 20 && X[i] < 40 && Y[i] < yl) yl = Y[i];
    var sx = 0, sy = 0, cn = 0;
    for (i = 0; i < n; i++) if (X[i] > 20 && X[i] < 40 && Y[i] < yl + .6) { sx += X[i]; sy += Y[i]; cn++; }
    F.D06 = (m * (sx / cn) + c0 - sy / cn) / Math.sqrt(1 + m * m);
    // wall thickness at four stations (our own positions)
    function span(cond, axis) {
      var lo2 = 1e9, hi2 = -1e9, any = false;
      for (var j = 0; j < n; j++) if (cond(X[j], Y[j])) { var v = axis ? Y[j] : X[j]; if (v < lo2) lo2 = v; if (v > hi2) hi2 = v; any = true; }
      return any ? hi2 - lo2 : NaN;
    }
    var W = [
      span(function (x, y) { return Math.abs(x + 25) < 1.5 && y > -1; }, 1),
      span(function (x, y) { return Math.abs(y + 5) < 1.5 && x < -40; }, 0),
      span(function (x, y) { return Math.abs(x + 52) < 1.5 && y < -12; }, 1)
    ];
    var dn = Math.hypot(26.4, 8.8), ux = 26.4 / dn, uy = -8.8 / dn, nx = -uy, ny = ux, mx0 = (2.4 + 28.8) / 2 + 3.0, my0 = (-3.36 - 12.16) / 2 + 1.5;
    var lo3 = 1e9, hi3 = -1e9;
    for (i = 0; i < n; i++) if (Math.abs((X[i] - mx0) * ux + (Y[i] - my0) * uy) < 2) { var d = (X[i] - mx0) * nx + (Y[i] - my0) * ny; if (d < lo3) lo3 = d; if (d > hi3) hi3 = d; }
    W.push(hi3 - lo3);
    return { F: F, W: W };
  }

  // ---- generic face-pair dimensions (found by tools/infer-dims.js): median edge position at each of two straight faces
  function edgeLocal(blob, T) {
    var c = Math.cos(T.th), sn = Math.sin(T.th), s = T.s, bw = blob.bw, bh = blob.bh, m = blob.m, X = [], Y = [], x, y;
    for (y = 0; y < bh; y++) for (x = 0; x < bw; x++) if (m[y * bw + x]) {
      var e = x === 0 || y === 0 || x === bw - 1 || y === bh - 1 || !m[y * bw + x - 1] || !m[y * bw + x + 1] || !m[(y - 1) * bw + x] || !m[(y + 1) * bw + x]; if (!e) continue;
      var px = x + .5 - T.tx, py = y + .5 - T.ty; X.push((c * px + sn * py) / s); Y.push((-sn * px + c * py) / s);
    }
    return { X: X, Y: Y };
  }
  function facePos(E, ax, pos, lo, hi, K) {
    var win = 0.03 / K, m = (hi - lo) * .1, vals = [], U = ax ? E.Y : E.X, W = ax ? E.X : E.Y, i;
    for (i = 0; i < U.length; i++) if (W[i] >= lo + m && W[i] <= hi - m && Math.abs(U[i] - pos) < win) vals.push(U[i]);
    return vals.length >= 15 ? med(vals) : NaN;
  }
  function measureDims(blob, T, defs, scale) {
    var K = scale / PPI, E = edgeLocal(blob, T), out = {};
    defs.forEach(function (d) { var a = facePos(E, d.axis, d.a, d.lo, d.hi, K), b = facePos(E, d.axis, d.b, d.lo, d.hi, K); if (isFinite(a) && isFinite(b)) out[d.tool] = Math.abs(b - a) * K; });
    return out;
  }

  // ---- coverage grid in the part's frame (0..255), sampled from the scan mask
  function coverage(blob, T, G) {
    G = G || GRID; var nx = G.nx, ny = G.ny, out = new Uint8Array(nx * ny), c = Math.cos(T.th), s = Math.sin(T.th), bw = blob.bw, bh = blob.bh, m = blob.raw || blob.m, gx, gy;   // the unfilled scan, so the chambers of hollow profiles stay empty in the average picture
    function at(x, y) { return (x < 0 || y < 0 || x >= bw || y >= bh) ? 0 : m[y * bw + x]; }
    for (gy = 0; gy < ny; gy++) {
      var y = G.y0 + (gy + .5) * G.cell;
      for (gx = 0; gx < nx; gx++) {
        var x = G.x0 + (gx + .5) * G.cell;
        var u = c * x * T.s - s * y * T.s + T.tx - .5, v = s * x * T.s + c * y * T.s + T.ty - .5;
        var u0 = Math.floor(u), v0 = Math.floor(v);
        if (u0 < -1 || v0 < -1 || u0 >= bw || v0 >= bh) continue;
        var fu = u - u0, fv = v - v0;
        var S = (at(u0, v0) * (1 - fu) + at(u0 + 1, v0) * fu) * (1 - fv) + (at(u0, v0 + 1) * (1 - fu) + at(u0 + 1, v0 + 1) * fu) * fv;
        out[gy * nx + gx] = Math.round(S * 255);
      }
    }
    return out;
  }

  // ---- distance from a point to the outline (negative inside)
  function distOutline(V, p) {
    var best = 1e9, n = V.length, i, j;
    for (i = 0; i < n; i++) {
      var a = V[i], b = V[(i + 1) % n], dx = b[0] - a[0], dy = b[1] - a[1], L = dx * dx + dy * dy;
      var t = L ? ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / L : 0; t = Math.max(0, Math.min(1, t));
      var d = Math.hypot(a[0] + t * dx - p[0], a[1] + t * dy - p[1]); if (d < best) best = d;
    }
    var ins = false;
    for (i = 0, j = n - 1; i < n; j = i++) { var a2 = V[i], b2 = V[j]; if ((a2[1] > p[1]) !== (b2[1] > p[1]) && p[0] < (b2[0] - a2[0]) * (p[1] - a2[1]) / (b2[1] - a2[1]) + a2[0]) ins = !ins; }
    return ins ? -best : best;
  }
  // edge pixels of the scan with signed deviation from the drawing in inches (+ = extra material)
  function deviations(V, blob, T) {
    var c = Math.cos(T.th), sn = Math.sin(T.th), bw = blob.bw, bh = blob.bh, m = blob.m, out = [], x, y, devs = [];
    for (y = 0; y < bh; y++) for (x = 0; x < bw; x++) if (m[y * bw + x]) {
      var e = x === 0 || y === 0 || x === bw - 1 || y === bh - 1 || !m[y * bw + x - 1] || !m[y * bw + x + 1] || !m[(y - 1) * bw + x] || !m[(y + 1) * bw + x];
      if (!e) continue;
      var px = x + .5 - T.tx, py = y + .5 - T.ty, d = -distOutline(V, [(c * px + sn * py) / T.s, (-sn * px + c * py) / T.s]) * (T.s / PPI);
      out.push([x + .5, y + .5, d]); devs.push(d);
    }
    devs.sort(function (a, b) { return a - b; });
    var q = function (f) { return devs[Math.min(devs.length - 1, Math.floor(devs.length * f))]; };
    var w3 = 0, w5 = 0, i;
    for (i = 0; i < devs.length; i++) { if (Math.abs(devs[i]) <= .003) w3++; if (Math.abs(devs[i]) <= .005) w5++; }
    return { pts: out, stats: { n: devs.length, max: devs[devs.length - 1], min: devs[0], p99: q(.99), p01: q(.01), within3: w3 / devs.length, within5: w5 / devs.length } };
  }

  // grid in the part's frame, 0.25 drawing units per cell, 5 units of margin
  function gridFor(V) {
    var x0 = 1e9, x1 = -1e9, y0 = 1e9, y1 = -1e9; V.forEach(function (p) { x0 = Math.min(x0, p[0]); x1 = Math.max(x1, p[0]); y0 = Math.min(y0, p[1]); y1 = Math.max(y1, p[1]); });
    var g = { x0: Math.floor(x0 - 5), y0: Math.floor(y0 - 5), cell: 0.25 }; g.nx = Math.ceil((Math.ceil(x1 + 5) - g.x0) / g.cell); g.ny = Math.ceil((Math.ceil(y1 + 5) - g.y0) / g.cell); return g;
  }
  // ---- one-call analysis of a scan picture. part = {outline, scale, grid, features(bool)}
  function analyze(part, gray, w, h, warmTh) {
    var blob = blobFromGray(gray, w, h); if (!blob) return { ok: false, why: 'no part found in picture' };
    var V = part.outline, T = fit(V, blob, warmTh == null ? part.th0 : warmTh, part.scale);
    var rec = { ok: T.iou >= .85, iou: T.iou, th: T.th, tx: T.tx, ty: T.ty, area: blob.area };
    if (rec.iou >= .6) {
      var P = localPoints(blob, T); rec.cov = coverage(blob, T, part.grid || GRID); rec.cv = 2;
      if (part.features) { var fw = features(P); rec.F = fw.F; rec.W = fw.W; }
      if (part.dimDefs) { rec.D = measureDims(blob, T, part.dimDefs, part.scale); rec.dv = part.dimVer; }
    }
    return { rec: rec, blob: blob, pose: T };
  }

  // ---- inches from the stored features (V819)
  function dimsV819(F, W) {
    var d = { Dim01: (F.XH_max - F.XL_med) * K, Dim02: (F.YTop - F.YBot_min) * K, Dim03: (F.XT_max - F.XL_med) * K, Dim05: (F.XS - F.XL_med) * K, Dim06: F.D06 * K, Item8: (F.XT_max - F.XS) * K };
    if (W) d.walls = W.map(function (v) { return v * K; });
    return d;
  }

  return { gridFor: gridFor, nm: nm, withPrefix: withPrefix, K: K, PPI: PPI, PX_PER_UNIT: PX_PER_UNIT, GRID: GRID, blobFromGray: blobFromGray, centroid: centroid, mkPose: mkPose, xf: xf, iouPoly: iouPoly, fit: fit, localPoints: localPoints, features: features,
    coverage: coverage, deviations: deviations, analyze: analyze, dimsV819: dimsV819, distOutline: distOutline };
})();
if (typeof module !== 'undefined' && module.exports) module.exports = QC;
