/* ---------- Average overlay view: every scan stacked in the part's own frame ---------- */
var AV = { mode: 'avg', n: 'all', line: '', days: 'all', op: .4, C: null, stats: null, map: null, part: null };
function avPick() {
  var p = APP.part, P = DB.parts[p], recs = [];
  if (!P || !PARTS[p]) return { ids: [], recs: [] };
  var last = msOf(P.last), from = -1e18;
  if (AV.days === '3d') from = last - 3 * 864e5; else if (AV.days === '1d') from = last - 864e5;
  var ids = P.ids.filter(function (id) { var s = DB.scans[id], an = s.image && AN[s.image]; return an && an.ok && an.cov && msOf(s.ts) >= from && (!AV.line || s.line === AV.line); });
  if (AV.n !== 'all') ids = ids.slice(-(+AV.n));
  ids.forEach(function (id) { recs.push(AN[DB.scans[id].image]); });
  return { ids: ids, recs: recs };
}
function avCompute() {
  var G = PARTS[APP.part].grid, pk = avPick(), N = G.nx * G.ny, sum = new Float32Array(N), i, k;
  pk.recs.forEach(function (r) { var c = r.cov; for (k = 0; k < N; k++) sum[k] += c[k]; });
  var n = pk.recs.length, C = new Float32Array(N); if (n) for (k = 0; k < N; k++) C[k] = sum[k] / (255 * n);
  AV.C = n ? C : null; AV.n_used = n;
  if (!n) { AV.stats = null; return; }
  // compare with the drawing at the same grid
  var cv = document.createElement('canvas'); cv.width = G.nx; cv.height = G.ny; var g = cv.getContext('2d'), V = PARTS[APP.part].outline;
  g.fillStyle = '#000'; g.beginPath(); V.forEach(function (p, j) { var X = (p[0] - G.x0) / G.cell, Y = (p[1] - G.y0) / G.cell; if (j) g.lineTo(X, Y); else g.moveTo(X, Y); }); g.closePath(); g.fill();
  var dd = g.getImageData(0, 0, G.nx, G.ny).data, extra = 0, short = 0, band = 0, perim = 0, cellA = G.cell * G.cell * partK(APP.part) * partK(APP.part);
  for (i = 0; i < V.length; i++) { var a = V[i], b = V[(i + 1) % V.length]; perim += Math.hypot(a[0] - b[0], a[1] - b[1]) * partK(APP.part); }
  for (k = 0; k < N; k++) { var D = dd[k * 4 + 3] > 127, M = C[k] >= .5; if (M && !D) extra++; if (!M && D) short++; if (C[k] > .05 && C[k] < .95) band++; }
  var ious = pk.recs.map(function (r) { return r.iou; });
  AV.stats = { n: n, extra: extra * cellA / perim, short: short * cellA / perim, band: band * cellA / perim, iou: mean(ious), perim: perim, first: pk.ids[0], last: pk.ids[n - 1] };
}
function renderAvg() {
  var p = APP.part, P = DB.parts[p];
  if (!PARTS[p]) { $('av-body').style.display = 'none'; $('av-none').style.display = ''; $('av-none').innerHTML = 'No drawing outline is loaded for <b>' + esc(p) + '</b> yet, so there is nothing to overlay. Parts with an outline: ' + Object.keys(PARTS).join(', ') + '.'; return; }
  $('av-body').style.display = ''; $('av-none').style.display = 'none';
  if (AV.part !== p) { AV.part = p; AV.line = ''; var lines = {}; P.ids.forEach(function (id) { var l = DB.scans[id].line; if (l) lines[l] = 1; }); $('av-line').innerHTML = '<option value="">all lines</option>' + Object.keys(lines).sort().map(function (l) { return '<option>' + l + '</option>'; }).join(''); }
  AV.map.setPart(p); avCompute(); avStats(); AV.map.size() && AV.map.req(); avLegend();
}
function avStats() {
  var s = AV.stats, nAn = 0, nAll = 0, P = DB.parts[APP.part];
  P.ids.forEach(function (id) { nAll++; var im = DB.scans[id].image; if (im && AN[im] && AN[im].ok) nAn++; });
  if (!s) { $('av-stats').innerHTML = '<div class="msg">' + (nAn ? 'No analysed scans match these filters.' : 'No scans of this part have been compared with its outline yet. That is being done now for the last 7 days (see the top bar); it is done once and then shared with every PC.') + '</div>'; return; }
  var mm = function (x) { return (x * 25.4).toFixed(2); };
  $('av-stats').innerHTML =
    '<div class="card"><h2>Scans stacked</h2><div class="big">' + s.n + '</div><div class="dim">of ' + nAll + ' ' + esc(APP.part) + ' scans (' + nAn + ' analysed)<br>' + niceTs(DB.scans[s.first].ts) + ' &rarr; ' + niceTs(DB.scans[s.last].ts) + '<br>mean fit to drawing ' + Math.round(s.iou * 100) + '%</div></div>' +
    '<div class="card"><h2>Average vs drawing</h2><div>Extra material along the edge: <b style="color:#2166ac">' + fmt(s.extra, 4) + ' in</b><br>Short along the edge: <b style="color:#c46a00">' + fmt(s.short, 4) + ' in</b></div><div class="dim">average thickness of the mismatch band (' + mm(s.extra) + ' / ' + mm(s.short) + ' mm) over the ' + s.perim.toFixed(1) + ' in outline</div></div>' +
    '<div class="card"><h2>Scatter between scans</h2><div>Edge band: <b>' + fmt(s.band, 4) + ' in</b> wide</div><div class="dim">width of the zone where some scans have material and others do not (5&ndash;95%). Small = the process repeats well.</div></div>';
}
function avLegend() {
  $('av-leg').innerHTML = AV.mode === 'avg' ? '<b style="color:#4f7fc4">Blue</b> = where the scans have material (darker = more of them). Fuzzy edge = scan-to-scan scatter. <b style="color:#c46a00">Orange tint</b> = the drawing (slider). Black line = drawing edge.'
    : AV.mode === 'diff' ? '<b>Average outline</b> (material in at least half the scans) against the drawing: <b style="color:#888">grey</b> = matches, <b style="color:#2166ac">blue</b> = extra material, <b style="color:#c46a00">orange</b> = short.'
    : '<b>Where the scans disagree.</b> White = all scans agree, yellow &rarr; red = more disagreement. Bright red edges are the spots the extrusion moves most.';
}
function avDraw(m, g, RW, RH, s, view) {
  g.fillStyle = '#fff'; g.fillRect(0, 0, RW, RH); var C = AV.C, G = PARTS[APP.part] && PARTS[APP.part].grid, V = PARTS[APP.part] && PARTS[APP.part].outline; if (!C || !V) return;
  if (!m.off || m.off.width !== RW || m.off.height !== RH) { m.off = document.createElement('canvas'); m.off.width = RW; m.off.height = RH; }
  var og = m.off.getContext('2d'); og.clearRect(0, 0, RW, RH); og.fillStyle = '#000'; polyPath(og, V, view, RW, RH, s, PARTS[APP.part].holes); og.fill('evenodd');
  var dd = og.getImageData(0, 0, RW, RH).data, im = g.createImageData(RW, RH), o = im.data, mode = AV.mode, opac = AV.op, nx = G.nx, ny = G.ny, X, Y;
  function c_(x, y) { return (x < 0 || y < 0 || x >= nx || y >= ny) ? 0 : C[y * nx + x]; }
  for (Y = 0; Y < RH; Y++) {
    var y = (Y + .5 - RH / 2) / s + view.cy, gy = (y - G.y0) / G.cell - .5, y0 = Math.floor(gy), fv = gy - y0;
    for (X = 0; X < RW; X++) {
      var x = (X + .5 - RW / 2) / s + view.cx, gx = (x - G.x0) / G.cell - .5, x0 = Math.floor(gx), fu = gx - x0;
      var S = (c_(x0, y0) * (1 - fu) + c_(x0 + 1, y0) * fu) * (1 - fv) + (c_(x0, y0 + 1) * (1 - fu) + c_(x0 + 1, y0 + 1) * fu) * fv;
      var D = dd[(Y * RW + X) * 4 + 3] / 255, r, gg, bb;
      if (mode === 'avg') { r = 255 * (1 - S) + 70 * S; gg = 255 * (1 - S) + 120 * S; bb = 255 * (1 - S) + 190 * S; var q = opac * D; r = r * (1 - q) + 255 * q; gg = gg * (1 - q) + 140 * q; bb = bb * (1 - q); }
      else if (mode === 'diff') { var Sb = S >= .5 ? 1 : 0, mn = Math.min(Sb, D), ex = Sb - mn, sh = D - mn, T = Math.max(Sb, D); r = 255 * (1 - T) + (215 * mn + 33 * ex + 235 * sh); gg = 255 * (1 - T) + (215 * mn + 102 * ex + 120 * sh); bb = 255 * (1 - T) + (215 * mn + 172 * ex); }
      else { var h = Math.min(1, 4 * S * (1 - S)); r = 255; gg = 255 - 215 * h * h - 20 * h; bb = 255 - 255 * Math.min(1, h * 1.6); }
      var k = (Y * RW + X) * 4; o[k] = r; o[k + 1] = gg; o[k + 2] = bb; o[k + 3] = 255;
    }
  }
  g.putImageData(im, 0, 0);
  g.save(); g.strokeStyle = '#111'; g.lineWidth = 1.2 * m.dpr; polyPath(g, V, view, RW, RH, s, PARTS[APP.part].holes); g.stroke(); g.restore(); scaleBar(g, RW, RH, s, m.dpr, partK(APP.part));
}
function avWire() {
  AV.map = MapView($('av-map'), avDraw, function () { return partBounds(APP.part); });
  Array.prototype.forEach.call(document.getElementsByName('av-v'), function (r) { r.addEventListener('change', function () { AV.mode = r.value; avLegend(); AV.map.req(); }); });
  $('av-op').addEventListener('input', function (e) { AV.op = e.target.value / 100; AV.map.req(); });
  $('av-zin').onclick = function () { AV.map.zoom(1.4, AV.map.CW / 2, AV.map.CH / 2); }; $('av-zout').onclick = function () { AV.map.zoom(1 / 1.4, AV.map.CW / 2, AV.map.CH / 2); }; $('av-zr').onclick = function () { AV.map.reset(); };
  $('av-n').onchange = function () { AV.n = this.value; renderAvg(); }; $('av-days').onchange = function () { AV.days = this.value; renderAvg(); }; $('av-line').onchange = function () { AV.line = this.value; renderAvg(); };
  $('av-print').onclick = function () { printView('Scan Watch ' + APP.part + ' average overlay'); };
}
