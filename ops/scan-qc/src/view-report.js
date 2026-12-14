/* ---------- zoom / pan canvas helper ---------- */
var MAPB = { x0: -66, x1: 40, y0: -28, y1: 15 };
function MapView(cv, draw, boundsOf) {
  var m = { view: { sc: 5, cx: -13, cy: -6.5 }, cv: cv, pend: false, dpr: Math.min(2, window.devicePixelRatio || 1), fitted: false };
  m.size = function () {
    var r = cv.getBoundingClientRect(); if (r.width < 20) return false;
    m.CW = r.width; m.CH = r.height; cv.width = Math.round(r.width * m.dpr); cv.height = Math.round(r.height * m.dpr);
    if (!m.fitted) m.reset(); return true;
  };
  m.bounds = boundsOf; m.reset = function () { var B = m.bounds(); m.fitted = true; m.view = { sc: Math.min(m.CW / (B.x1 - B.x0), m.CH / (B.y1 - B.y0)), cx: (B.x0 + B.x1) / 2, cy: (B.y0 + B.y1) / 2 }; m.req(); };
  m.setPart = function (p) { if (m.part !== p) { m.part = p; var B = m.bounds(); cv.style.aspectRatio = Math.max(1, Math.min(2.6, (B.x1 - B.x0) / (B.y1 - B.y0))).toFixed(2) + ' / 1'; m.fitted = false; if (m.size()) m.req(); } };
  m.req = function () { if (!m.pend) { m.pend = true; requestAnimationFrame(function () { m.pend = false; if (m.CW) draw(m, cv.getContext('2d'), cv.width, cv.height, m.view.sc * m.dpr, m.view); }); } };
  m.zoom = function (f, x, y) { var v = m.view, s = v.sc, lx = (x - m.CW / 2) / s + v.cx, ly = (y - m.CH / 2) / s + v.cy; v.sc = Math.max(m.CW / 400, Math.min(m.CW / 3, s * f)); v.cx = lx - (x - m.CW / 2) / v.sc; v.cy = ly - (y - m.CH / 2) / v.sc; m.req(); };
  cv.addEventListener('wheel', function (e) { e.preventDefault(); var r = cv.getBoundingClientRect(); m.zoom(e.deltaY < 0 ? 1.2 : 1 / 1.2, e.clientX - r.left, e.clientY - r.top); }, { passive: false });
  var drag = null;
  cv.addEventListener('mousedown', function (e) { drag = [e.clientX, e.clientY, m.view.cx, m.view.cy]; });
  window.addEventListener('mouseup', function () { drag = null; });
  window.addEventListener('mousemove', function (e) { if (!drag) return; m.view.cx = drag[2] - (e.clientX - drag[0]) / m.view.sc; m.view.cy = drag[3] - (e.clientY - drag[1]) / m.view.sc; m.req(); });
  // print: canvases are drawn asynchronously, so hand the printer a finished picture instead
  var pimg = document.createElement('img'); pimg.className = 'printimg'; cv.parentNode.insertBefore(pimg, cv.nextSibling);
  m.snapshot = function () {
    var B = m.bounds(), W = 1500, H = Math.round(W * (B.y1 - B.y0) / (B.x1 - B.x0)); H = Math.max(Math.round(W / 2.6), Math.min(H, W)); var c2 = document.createElement('canvas'); c2.width = W; c2.height = H;
    var v = { sc: Math.min(W / (B.x1 - B.x0), H / (B.y1 - B.y0)), cx: (B.x0 + B.x1) / 2, cy: (B.y0 + B.y1) / 2 };
    draw({ dpr: 1, off: null, CW: W, CH: H }, c2.getContext('2d'), W, H, v.sc, v);
    pimg.src = c2.toDataURL('image/png');
  };
  if (window.ResizeObserver) new ResizeObserver(function () { if (m.size()) m.req(); }).observe(cv);
  return m;
}
function scaleBar(g, RW, RH, s, dpr, K) { // 0.050 in
  var ul = 1 / K, len = 0.05 * ul * s;
  g.fillStyle = 'rgba(255,255,255,.85)'; g.fillRect(8 * dpr, RH - 26 * dpr, len + 76 * dpr, 20 * dpr);
  g.strokeStyle = '#111'; g.lineWidth = 2 * dpr; g.beginPath(); g.moveTo(14 * dpr, RH - 14 * dpr); g.lineTo(14 * dpr + len, RH - 14 * dpr); g.moveTo(14 * dpr, RH - 18 * dpr); g.lineTo(14 * dpr, RH - 10 * dpr); g.moveTo(14 * dpr + len, RH - 18 * dpr); g.lineTo(14 * dpr + len, RH - 10 * dpr); g.stroke();
  g.fillStyle = '#111'; g.font = (10 * dpr) + 'px Arial'; g.textBaseline = 'middle'; g.fillText('0.050 in', 22 * dpr + len, RH - 14 * dpr);
}
function polyPath(g, poly, view, RW, RH, s, holes) { g.beginPath(); [poly].concat(holes || []).forEach(function (pl) { pl.forEach(function (p, i) { var X = (p[0] - view.cx) * s + RW / 2, Y = (p[1] - view.cy) * s + RH / 2; if (i) g.lineTo(X, Y); else g.moveTo(X, Y); }); g.closePath(); }); }

/* ---------- Scan report view ---------- */
var RP = { id: null, mode: 'ov', op: .45, cur: null, token: 0, map: null };
function openReport(id) { var s = DB.scans[id]; if (!s) return; APP.part = s.part; RP.id = id; showTab('report'); }
function rpFillSelect() {
  var P = DB.parts[APP.part]; if (!P) { $('rp-scan').innerHTML = ''; return; }
  var ids = P.ids.slice().reverse(), h = '';
  ids.forEach(function (id) { var s = DB.scans[id]; h += '<option value="' + esc(id) + '">' + niceTs(s.ts) + ' &nbsp;' + esc(s.c.slice(0, 40)) + '</option>'; });
  $('rp-scan').innerHTML = h;
  if (!RP.id || !DB.scans[RP.id] || DB.scans[RP.id].part !== APP.part) RP.id = ids[0];
  $('rp-scan').value = RP.id;
}
function inl(v, l) { return v >= l[0] - 1e-9 && v <= l[1] + 1e-9; }
function rpBar(l, o, s, op, peers, w) {
  var lo = l[0] - (l[1] - l[0]) * .8, hi = l[1] + (l[1] - l[0]) * .8, X = function (v) { return 4 + (v - lo) / (hi - lo) * (w - 8); };
  var svg = '<svg width="' + w + '" height="18" style="vertical-align:middle"><rect x="' + X(l[0]) + '" y="4" width="' + (X(l[1]) - X(l[0])) + '" height="10" fill="#d9eedf" stroke="#6aa57d"/>';
  peers.forEach(function (v) { if (v == null || isNaN(v)) return; svg += '<line x1="' + X(v) + '" x2="' + X(v) + '" y1="6" y2="12" stroke="#777" stroke-opacity=".45"/>'; });
  if (s != null) svg += '<circle cx="' + X(s) + '" cy="9" r="3.2" fill="#fff" stroke="#222" stroke-width="1.4"/>';
  if (o != null) svg += '<path d="M' + X(o) + ' 2 l4 7 l-4 7 l-4 -7z" fill="' + (op ? '#0b5a28' : '#a40000') + '" stroke="#fff" stroke-width=".8"/>';
  return svg + '</svg>';
}
function rpRes(v, l) { return inl(v, l) ? '<span class="pass">PASS</span>' : '<span class="fail">FAIL (' + (v > l[1] ? '+' + (v - l[1]).toFixed(3) : '-' + (l[0] - v).toFixed(3)) + ')</span>'; }
function rpPeers(P, tool, id) { var i = P.ids.indexOf(id), out = []; P.ids.slice(Math.max(0, i - 60), i).forEach(function (pid) { var d = DB.vals[pid][tool]; out.push(d ? d.v : null); }); return out; }
function rpLimits(p, tool, fallback) { var L = DB.parts[p].lim[tool]; return L ? [L.lo, L.hi] : fallback; }
function renderReport() {
  rpFillSelect();
  var id = RP.id, s = DB.scans[id]; if (!s) { $('rp-body').innerHTML = '<div class="msg">No scans yet.</div>'; return; }
  var p = s.part, P = DB.parts[p], lib = PARTS[p], v = DB.vals[id], an = s.image && AN[s.image];
  var o = (an && an.ok && an.F) ? QC.dimsV819(an.F, an.W) : null, D = (an && an.ok && an.D) || null;
  var rows = [], oFail = [], sFail = [], nVer = 0;
  function addRow(r) { rows.push(r); }
  if (lib && lib.items) {
    lib.items.forEach(function (it) {
      var sv = v[it.tool] ? v[it.tool].v : null, l = rpLimits(p, it.tool, it.lim), ov = (o && it.ours) ? o[it.ours] : null;
      addRow({ item: it.item, name: it.name, tool: it.tool, l: l, o: ov, s: sv, ver: it.verified && o, peers: rpPeers(P, it.tool, id) });
    });
    // walls: one combined row (our stations are not the scanner's)
    var wl = lib.walls, wv = wl.tools.map(function (t) { return v[t] ? v[t].v : null; }).filter(function (x) { return x != null; }), wlim = rpLimits(p, wl.tools[0], wl.lim);
    addRow({ item: wl.item, name: wl.name, tool: 'walls', l: wlim, wall: true, wo: o ? o.walls : null, ws: wv, ver: !!o, peers: rpPeers(P, wl.tools[0], id) });
    lib.extra.forEach(function (it) { addRow({ item: it.item, name: it.name, tool: it.ours, l: it.lim, o: o ? o[it.ours] : null, s: null, ver: !!o, note: it.note, peers: [] }); });
  } else {
    P.tools.forEach(function (t) { if (v[t] && v[t].v != null && P.lim[t]) addRow({ item: t, name: '', tool: t, l: [P.lim[t].lo, P.lim[t].hi], o: D && D[t] != null && lib && lib.dimTier && lib.dimTier[t] ? D[t] : null, s: v[t].v, ver: !!(D && lib && lib.dimTier && lib.dimTier[t] === 'tracks'), peers: rpPeers(P, t, id) }); });
  }
  var body = '', diffs = 0;
  rows.forEach(function (r) {
    var l = r.l, tr = '';
    if (r.wall) {
      var mo = r.wo ? mean(r.wo) : null, ms = r.ws.length ? mean(r.ws) : null, nof = r.wo ? r.wo.filter(function (x) { return !inl(x, l); }).length : 0, nsf = r.ws.filter(function (x) { return !inl(x, l); }).length;
      var rng = function (a) { return a && a.length ? Math.min.apply(0, a).toFixed(3) + '&ndash;' + Math.max.apply(0, a).toFixed(3) : '&ndash;'; };
      if (r.wo && nof) oFail.push('Walls (' + nof + ' of 4)'); if (nsf) sFail.push('Walls (' + nsf + ' of ' + r.ws.length + ')');
      tr = '<tr class="' + (nof ? 'f' : '') + '"><td><b>' + r.item + '</b> ' + esc(r.name) + '</td><td class="n">' + fmt(l[0]) + '&ndash;' + fmt(l[1]) + '</td><td>' + rpBar(l, mo, ms, !nof, r.peers, 110) + '</td><td class="n">' + (r.wo ? rng(r.wo) : '<span class="dim">&hellip;</span>') + '</td><td class="n">' + rng(r.ws) + '</td><td class="n">' + ((mo != null && ms != null) ? sgn(mo - ms, 4) + '<br><span class="dim">of means</span>' : '') + '</td><td>' + (r.wo ? (nof ? '<span class="fail">' + nof + ' of 4 FAIL</span>' : '<span class="pass">PASS</span>') : '') + '</td><td>' + (r.ws.length ? (nsf ? '<span class="fail">' + nsf + ' FAIL</span>' : '<span class="pass">PASS</span>') : '') + '</td></tr>';
    } else {
      var op = r.o == null ? null : inl(r.o, l), sp = r.s == null ? null : inl(r.s, l);
      if (r.ver && op === false) { oFail.push(r.item); } if (sp === false) sFail.push(r.item);
      if (r.ver) nVer++; if (r.ver && sp !== null && op !== sp) diffs++;
      tr = '<tr class="' + (r.ver && op === false ? 'f' : '') + '"><td><b>' + r.item + '</b> ' + esc(r.name) + (r.tool && /^Dim/.test(r.tool) && r.tool !== r.item ? ' <span class="dim">' + r.tool + '</span>' : '') + '</td><td class="n">' + fmt(l[0]) + '&ndash;' + fmt(l[1]) + '</td><td>' + rpBar(l, r.o, r.s, op, r.peers, 110) + '</td><td class="n">' + (r.o == null ? (lib && !o && !D && an !== undefined && !(an && an.ok === false) ? '<span class="dim">&hellip;</span>' : '<span class="dim">' + (r.ver === false && lib ? 'n/a' : '&ndash;') + '</span>') : fmt(r.o) + (r.ver ? '' : ' <span class="dim">~</span>')) + '</td><td class="n">' + (r.s == null ? '<span class="dim">&ndash;</span>' : fmt(r.s)) + '</td><td class="n">' + ((r.o == null || r.s == null) ? '' : sgn(r.o - r.s)) + '</td><td>' + (op === null ? '' : (r.ver ? rpRes(r.o, l) : '<span class="dim">unverified</span>')) + '</td><td>' + (sp === null ? '<span class="dim">&ndash;</span>' : rpRes(r.s, l)) + '</td></tr>';
    }
    body += tr;
  });
  var verdict;
  if (o || nVer) { var tot = oFail.length; verdict = '<span class="verdict ' + (tot ? 'fail' : 'pass') + '">' + (tot ? 'OUT OF SPEC &middot; ' + tot + ' item' + (tot > 1 ? 's' : '') : 'ALL MEASURED ITEMS IN SPEC') + '</span><div class="note">Ours: ' + (oFail.join(', ') || 'nothing failing') + '<br>Scanner: ' + (sFail.join(', ') || 'nothing failing') + (o ? '<br>Dim04 and Dim06 are not counted in ours (not verified)' : '<br>Only the ' + nVer + ' dimensions that tracked the scanner on test scans are counted in ours; the rest are scanner-only or marked ~') + '</div>'; }
  else { var n2 = sFail.length; verdict = '<span class="verdict ' + (n2 ? 'fail' : 'pass') + '">' + (n2 ? 'SCANNER: OUT OF SPEC &middot; ' + n2 : 'SCANNER: ALL IN SPEC') + '</span><div class="note">' + (sFail.join(', ') || 'nothing failing') + ((lib && lib.items) || (lib && lib.dimDefs) ? '<br>Our own check is ' + (an && an.ok === false ? 'not available for this scan (picture did not fit the drawing)' : 'being calculated…') : (lib ? '<br>Outline overlay only: our own measurements for this part are not defined yet.' : '<br>No drawing outline loaded for this part yet, so only the scanner’s numbers are shown.')) + '</div>'; }
  var showMap = !!lib; if (lib) RP.map.setPart(p);
  $('rp-map-wrap').style.display = showMap ? '' : 'none'; $('rp-ctl').style.display = showMap ? '' : 'none'; $('rp-stats').style.display = showMap ? '' : 'none'; $('rp-leg').style.display = showMap ? '' : 'none';
  $('rp-tb').innerHTML = body;
  var pi = profileInfo(p); $('rp-title').textContent = p + (profileTag(p) ? ' · ' + profileTag(p) : '') + (pi && pi.name !== p ? ' (' + pi.name + ')' : '');
  $('rp-hdr').innerHTML = 'Date/time: <b>' + s.ts.replace('T', ' ') + '</b> &nbsp; Scanner: <b>MV-09</b>' + (lib && lib.material ? ' &nbsp; Material: ' + lib.material : '') + (lib ? ' &nbsp; Drawing: ' + esc(lib.drawing) : '') + '<br>Operator comment: ' + esc(s.c) + (s.line ? ' &nbsp;<span class="dim">(line ' + s.line + ')</span>' : '') + '<br><span class="dim">Scan file: ' + esc(s.image) + '</span>';
  $('rp-verdict').innerHTML = verdict;
  $('rp-foot').innerHTML = lib && lib.items ? 'Method: the drawing outline (read from the ' + esc(p) + ' inspection sheet) is fitted to the scan picture at 600 pixels per inch; edges are measured in the part’s own frame, from the median of each face. Item 4 and the scanner’s exact wall-station positions are not reproduced; Dim06 follows the scanner on average but not scan to scan. Independent check: not a release record until validated.' : 'Scanner values and limits as recorded in the scanner export. Grey ticks show the previous 60 scans.';
  $('rp-sub').textContent = lib ? 'Scan picture + drawing outline' + (lib.items ? ', measured independently' : '') : 'Scanner values';
  if (lib) rpLoadPicture(id, p, s, rows);
}
async function rpLoadPicture(id, p, s, rows) {
  var tok = ++RP.token; RP.cur = null; $('rp-wait').style.display = '';
  try {
    if (!s.image || !DB.images || !DB.images[s.image]) { $('rp-wait').textContent = 'Scan picture not found in the folder.'; return; }
    var buf = await SRC.read(s.image), im = await decodeGray(buf); if (tok !== RP.token) return;
    var V = PARTS[p].outline, blob = QC.blobFromGray(im.g, im.w, im.h), rec = AN[s.image], T;
    if (!blob) { $('rp-wait').textContent = 'No part found in the picture.'; return; }
    if (rec && rec.th != null) { T = { th: rec.th, s: PARTS[p].scale, tx: rec.tx, ty: rec.ty }; }
    else { await tick(); var pt = PARTS[p]; T = QC.fit(V, blob, warm[p] == null ? pt.th0 : warm[p], pt.scale); if (tok !== RP.token) return; rec = { ok: T.iou >= .85, iou: T.iou, th: T.th, tx: T.tx, ty: T.ty, area: blob.area, cov: QC.coverage(blob, T, pt.grid), ver: ENGINE_VER }; if (pt.features) { var fw = QC.features(QC.localPoints(blob, T)); rec.F = fw.F; rec.W = fw.W; } AN[s.image] = rec; idb('an', 'readwrite', function (st) { st.put(rec, s.image); }); rowCache = {}; renderReportTableOnly(); }
    await tick(); var dev = QC.deviations(V, blob, T); if (tok !== RP.token) return;
    RP.cur = { id: id, blob: blob, T: T, dev: dev, poly: V, holes: PARTS[p].holes, iou: rec.iou };
    $('rp-wait').style.display = 'none'; rpStats(); RP.map.req();
  } catch (e) { $('rp-wait').textContent = 'Could not load the picture: ' + e; }
}
function renderReportTableOnly() { if (APP.tab === 'report') { var keep = RP.cur; renderReport(); } }
function rpStats() {
  var c = RP.cur, ds = c.dev.stats, wp = ds.max, wn = ds.min;
  $('rp-stats').innerHTML = '<span><b>' + Math.round(ds.within5 * 100) + '%</b> of the real outline within &plusmn;0.005 in of the drawing (' + Math.round(ds.within3 * 100) + '% within &plusmn;0.003)</span><span>Worst extra: <b style="color:#2166ac">' + sgn(wp) + ' in</b> &middot; worst short: <b style="color:#c46a00">' + fmt(wn) + ' in</b></span><span>Fit quality (overlap): <b>' + Math.round(c.iou * 100) + '%</b></span>';
}
function rpDraw(m, g, RW, RH, s, view) {
  var c = RP.cur; g.fillStyle = '#fff'; g.fillRect(0, 0, RW, RH); if (!c) return;
  var dpr = m.dpr, P = c.T, pc = Math.cos(P.th), ps = Math.sin(P.th), MW = c.blob.bw, MH = c.blob.bh, mask = c.blob.raw || c.blob.m;
  if (!m.off || m.off.width !== RW || m.off.height !== RH) { m.off = document.createElement('canvas'); m.off.width = RW; m.off.height = RH; }
  var og = m.off.getContext('2d'); og.clearRect(0, 0, RW, RH); og.fillStyle = '#000'; polyPath(og, c.poly, view, RW, RH, s, c.holes); og.fill('evenodd');
  var dd = og.getImageData(0, 0, RW, RH).data, im = g.createImageData(RW, RH), o = im.data, mode = RP.mode, opac = RP.op, X, Y;
  function m_(x, y) { return (x < 0 || y < 0 || x >= MW || y >= MH) ? 0 : mask[y * MW + x]; }
  for (Y = 0; Y < RH; Y++) {
    var y = (Y + .5 - RH / 2) / s + view.cy;
    for (X = 0; X < RW; X++) {
      var x = (X + .5 - RW / 2) / s + view.cx, u = pc * x * P.s - ps * y * P.s + P.tx - .5, v = ps * x * P.s + pc * y * P.s + P.ty - .5, S = 0, u0 = Math.floor(u), v0 = Math.floor(v);
      if (u0 >= -1 && v0 >= -1 && u0 < MW && v0 < MH) { var fu = u - u0, fv = v - v0; S = (m_(u0, v0) * (1 - fu) + m_(u0 + 1, v0) * fu) * (1 - fv) + (m_(u0, v0 + 1) * (1 - fu) + m_(u0 + 1, v0 + 1) * fu) * fv; }
      var D = dd[(Y * RW + X) * 4 + 3] / 255, r, gg, bb;
      if (mode === 'ov') { r = 255 * (1 - S) + 105 * S; gg = 255 * (1 - S) + 150 * S; bb = 255 * (1 - S) + 210 * S; var q = opac * D; r = r * (1 - q) + 255 * q; gg = gg * (1 - q) + 140 * q; bb = bb * (1 - q); }
      else { var mn = Math.min(S, D), ex = S - mn, sh = D - mn, T = Math.max(S, D); r = 255 * (1 - T) + (215 * mn + 33 * ex + 235 * sh); gg = 255 * (1 - T) + (215 * mn + 102 * ex + 120 * sh); bb = 255 * (1 - T) + (215 * mn + 172 * ex); }
      var k = (Y * RW + X) * 4; o[k] = r; o[k + 1] = gg; o[k + 2] = bb; o[k + 3] = 255;
    }
  }
  g.putImageData(im, 0, 0);
  g.save(); g.strokeStyle = '#111'; g.lineWidth = 1.3 * dpr; polyPath(g, c.poly, view, RW, RH, s, c.holes); g.stroke(); g.restore();
  scaleBar(g, RW, RH, s, dpr, partK(APP.part));
}
function rpLegend() { $('rp-leg').innerHTML = RP.mode === 'ov' ? '<b style="color:#4f7fc4">Blue</b> = the real scan. <b style="color:#c46a00">Orange tint</b> = the drawing, see-through (slider). <b>Black line</b> = drawing edge. Orange showing outside the blue = real part is <b>short</b> there; blue sticking out past the orange = <b>extra</b> material.' : '<b style="color:#888">Grey</b> = real part matches the drawing. <b style="color:#2166ac">Blue</b> = extra material (part sticks out past the drawing). <b style="color:#c46a00">Orange</b> = short (drawing has material the part lacks).'; }
function rpWire() {
  RP.map = MapView($('rp-map'), rpDraw, function () { return partBounds(APP.part); }); rpLegend();
  Array.prototype.forEach.call(document.getElementsByName('rp-v'), function (r) { r.addEventListener('change', function () { RP.mode = r.value; rpLegend(); RP.map.req(); }); });
  $('rp-op').addEventListener('input', function (e) { RP.op = e.target.value / 100; RP.map.req(); });
  $('rp-zin').onclick = function () { RP.map.zoom(1.4, RP.map.CW / 2, RP.map.CH / 2); }; $('rp-zout').onclick = function () { RP.map.zoom(1 / 1.4, RP.map.CW / 2, RP.map.CH / 2); }; $('rp-zr').onclick = function () { RP.map.reset(); };
  $('rp-scan').onchange = function () { RP.id = this.value; renderReport(); };
  function step(d) { var P = DB.parts[APP.part], i = P.ids.indexOf(RP.id) + d; if (i >= 0 && i < P.ids.length) { RP.id = P.ids[i]; renderReport(); } }
  $('rp-prev').onclick = function () { step(-1); }; $('rp-next').onclick = function () { step(1); };
  $('rp-print').onclick = function () { var s = DB.scans[RP.id]; printView('Scan Watch ' + s.part + ' report ' + s.ts.replace(/[T:]/g, ' ')); };
}
