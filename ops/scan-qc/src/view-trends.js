/* ---------- Trends view ---------- */
var TR = { part: null, tools: [], xm: 'time', rg: 'all', ma: 10, flt: '', line: '', so: true, ss: true, hover: null, R: null, x: null };
function trDefTools(p) {
  var P = DB.parts[p], t = P.tools, rw = partRows(p).filter(function (r) { return r.o; })[0];
  if (rw) { var d0 = t.filter(function (x) { return rw.o[x] != null && x !== 'Dim06'; }).slice(0, 4); if (d0.length) return d0; }
  var d = t.filter(function (x) { return /^Dim\d+$/.test(x); }).slice(0, 4); if (d.length < 2) d = t.slice(0, 4); return d;
}
function trRows() {
  var all = partRows(TR.part), last = all.length ? all[all.length - 1].t : 0, from = -1e18;
  if (TR.rg === '3d') from = last - 3 * 864e5; else if (TR.rg === '1d') from = last - 864e5;
  else if (TR.rg === 'last') { var d = new Date(last); d.setUTCHours(0, 0, 0, 0); from = d.getTime(); }
  return all.filter(function (r) { return r.t >= from && (!TR.flt || r.c.toLowerCase().indexOf(TR.flt) >= 0) && (!TR.line || r.line === TR.line); });
}
function statsOf(a, l) {
  var v = a.filter(function (x) { return x != null; }); if (!v.length) return null;
  var m = mean(v), sd = sdev(v), out = v.filter(function (x) { return x < l.lo - 1e-9 || x > l.hi + 1e-9; }).length;
  return { n: v.length, m: m, sd: sd, out: out, cpk: sd > 0 ? Math.min(l.hi - m, m - l.lo) / (3 * sd) : null };
}
function cpkc(c) { return c == null ? 'dim' : (c < 1 ? 'bad' : (c < 1.33 ? 'mid' : 'ok')); }
function trSetup() {
  var P = DB.parts[TR.part]; if (!P) return;
  var lines = {}; P.ids.forEach(function (id) { var l = DB.scans[id].line; if (l) lines[l] = 1; });
  $('tr-line').innerHTML = '<option value="">all lines</option>' + Object.keys(lines).sort().map(function (l) { return '<option>' + l + '</option>'; }).join('');
  $('tr-line').value = TR.line;
  var has = !!(PARTS[TR.part] && PARTS[TR.part].dims); $('tr-olab').style.display = has ? '' : 'none'; $('tr-oleg').style.display = has ? '' : 'none';
  var pop = '<div style="margin-bottom:4px"><button type="button" id="tr-pd">Dim only</button> <button type="button" id="tr-pa">All</button> <button type="button" id="tr-pn">None</button> <span class="dim">(up to 6 shown)</span></div><div class="cols">';
  P.tools.forEach(function (t) { pop += '<label><input type="checkbox" data-t="' + t + '"' + (TR.tools.indexOf(t) >= 0 ? ' checked' : '') + '> ' + t + '</label>'; });
  $('tr-pop').innerHTML = pop + '</div>';
  Array.prototype.forEach.call($('tr-pop').querySelectorAll('input'), function (c) { c.onchange = function () { TR.tools = Array.prototype.filter.call($('tr-pop').querySelectorAll('input'), function (x) { return x.checked; }).map(function (x) { return x.getAttribute('data-t'); }); renderTrends(); }; });
  $('tr-pd').onclick = function () { TR.tools = P.tools.filter(function (x) { return /^Dim\d+$/.test(x); }).slice(0, 6); trSetup(); renderTrends(); };
  $('tr-pa').onclick = function () { TR.tools = P.tools.slice(); trSetup(); renderTrends(); };
  $('tr-pn').onclick = function () { TR.tools = []; trSetup(); renderTrends(); };
}
function renderTrends() {
  var p = APP.part; if (!DB.parts[p]) { $('tr-panels').innerHTML = '<div class="msg">No data for this part yet.</div>'; return; }
  if (TR.part !== p) { TR.part = p; TR.tools = trDefTools(p); TR.line = ''; trSetup(); }
  var P = DB.parts[p], R = trRows(), box = $('tr-panels'), tools = TR.tools.filter(function (t) { return P.tools.indexOf(t) >= 0; }).slice(0, 6);
  box.innerHTML = '';
  if (!tools.length) { box.innerHTML = '<div class="msg">Pick at least one dimension (Dimensions menu).</div>'; $('tr-foot').textContent = ''; return; }
  if (!R.length) { box.innerHTML = '<div class="msg">No scans match the current range / filter.</div>'; return; }
  var X = R.map(function (r, i) { return TR.xm === 'time' ? r.t : i; }), x0 = Math.min.apply(0, X), x1 = Math.max.apply(0, X); if (x1 === x0) x1 = x0 + 1;
  R.forEach(function (r, i) { r.x = X[i]; });
  var hasO = R.some(function (r) { return r.o; });
  tools.forEach(function (t, k) {
    var ti = P.tools.indexOf(t), L = P.lim[t], sv = R.map(function (r) { return r.v[ti]; }), ov = R.map(function (r) { return r.o && r.o[t] != null ? r.o[t] : null; });
    var hasOurs = TR.so && ov.some(function (v) { return v != null; }), ss = statsOf(sv, L), os = hasOurs ? statsOf(ov, L) : null;
    var d = document.createElement('div'); d.className = 'panel';
    var lab = '<div class="lab"><div class="nm">' + t + (itemName(p, t) ? ' <span class="dim" style="font-weight:normal">' + esc(itemName(p, t)) + '</span>' : '') + '</div><div class="dim">limits ' + fmt(L.lo) + ' &ndash; ' + fmt(L.hi) + (L.nom != null ? ' &middot; nom ' + fmt(L.nom) : '') + '</div>';
    if (TR.ss && ss) lab += '<div class="st">Scanner n=' + ss.n + ' &middot; mean ' + fmt(ss.m) + ' &middot; sd ' + fmt(ss.sd, 4) + '<br>out of limit ' + ss.out + ' (' + Math.round(ss.out / ss.n * 100) + '%) &middot; <span class="cpk ' + cpkc(ss.cpk) + '">Cpk ' + fmt(ss.cpk, 2) + '</span></div>';
    if (os) lab += '<div class="st" style="color:#1f6fbf">Ours n=' + os.n + ' &middot; mean ' + fmt(os.m) + ' &middot; sd ' + fmt(os.sd, 4) + '<br>out ' + os.out + ' (' + Math.round(os.out / os.n * 100) + '%) &middot; <span class="cpk ' + cpkc(os.cpk) + '">Cpk ' + fmt(os.cpk, 2) + '</span>' + (t === 'Dim06' ? ' <span class="dim">(unverified)</span>' : '') + '</div>';
    d.innerHTML = lab + '</div><div class="cv"><canvas></canvas></div>'; box.appendChild(d);
    d._d = { t: t, L: L, sv: sv, ov: ov, hasOurs: hasOurs, last: k === tools.length - 1 }; d._cv = d.querySelector('canvas');
  });
  $('tr-foot').innerHTML = R.length + ' scans shown &middot; ' + R[0].ts.replace('T', ' ') + ' to ' + R[R.length - 1].ts.replace('T', ' ') + (hasO ? ' &middot; ours = independent measure from the scan picture (Dim06 unverified)' : '') + ' &middot; click a point to open that scan’s report';
  TR.R = R; TR.x = [x0, x1]; trDrawAll();
}
function trDrawAll() { if (!TR.R) return; Array.prototype.forEach.call($('tr-panels').querySelectorAll('.panel'), function (p) { if (p._d) trDrawPanel(p); }); }
function trDrawPanel(p) {
  var D = p._d, cv = p._cv, r = cv.parentNode.getBoundingClientRect(), dpr = window.devicePixelRatio || 1, W = Math.max(50, r.width), H = Math.max(40, r.height);
  cv.width = W * dpr; cv.height = H * dpr; var g = cv.getContext('2d'); g.scale(dpr, dpr);
  var R = TR.R, x0 = TR.x[0], x1 = TR.x[1], L = D.L, padL = 8, padR = 8, padT = 6, padB = D.last ? 18 : 4, vals = [];
  if (TR.ss) D.sv.forEach(function (v) { if (v != null) vals.push(v); }); if (D.hasOurs) D.ov.forEach(function (v) { if (v != null) vals.push(v); }); vals.push(L.lo, L.hi);
  var lo = Math.min.apply(0, vals), hi = Math.max.apply(0, vals), pd = (hi - lo) * .08 || .001; lo -= pd; hi += pd;
  var X = function (x) { return padL + (x - x0) / (x1 - x0) * (W - padL - padR); }, Y = function (v) { return padT + (1 - (v - lo) / (hi - lo)) * (H - padT - padB); };
  g.fillStyle = '#d6efdc'; g.fillRect(padL, Y(L.hi), W - padL - padR, Y(L.lo) - Y(L.hi)); g.strokeStyle = '#6aa57d'; g.lineWidth = 1; g.beginPath(); g.moveTo(padL, Y(L.hi)); g.lineTo(W - padR, Y(L.hi)); g.moveTo(padL, Y(L.lo)); g.lineTo(W - padR, Y(L.lo)); g.stroke();
  if (L.nom != null) { g.setLineDash([4, 3]); g.strokeStyle = '#4d8a63'; g.beginPath(); g.moveTo(padL, Y(L.nom)); g.lineTo(W - padR, Y(L.nom)); g.stroke(); g.setLineDash([]); }
  g.font = '10px Arial'; g.textBaseline = 'top'; var lastDay = null;
  R.forEach(function (rw) { var day = rw.ts.slice(0, 10); if (day !== lastDay) { lastDay = day; var x = X(rw.x); g.strokeStyle = 'rgba(0,0,0,.18)'; g.beginPath(); g.moveTo(x, padT); g.lineTo(x, H - padB); g.stroke(); if (D.last) { g.fillStyle = '#444'; g.fillText(day.slice(5), x + 2, H - padB + 3); } } });
  function series(vs, colr, dia) {
    var pts = []; R.forEach(function (rw, i) { var v = vs[i]; if (v != null) pts.push([X(rw.x), Y(v), v, i]); });
    if (TR.ma > 0 && pts.length > 2) {
      g.strokeStyle = colr; g.globalAlpha = .9; g.lineWidth = 1.8; g.beginPath();
      pts.forEach(function (q, j) { var a = Math.max(0, j - TR.ma + 1), s = 0, c = 0, m; for (m = a; m <= j; m++) { s += pts[m][2]; c++; } var y = Y(s / c), gap = j > 0 && TR.xm === 'time' && (R[q[3]].t - R[pts[j - 1][3]].t) > 4 * 36e5; if (j && !gap) g.lineTo(q[0], y); else g.moveTo(q[0], y); });
      g.stroke(); g.globalAlpha = 1;
    }
    pts.forEach(function (q) {
      var bad = q[2] < L.lo - 1e-9 || q[2] > L.hi + 1e-9;
      if (dia) { g.strokeStyle = colr; g.lineWidth = 1.2; g.beginPath(); g.moveTo(q[0], q[1] - 3.2); g.lineTo(q[0] + 3.2, q[1]); g.lineTo(q[0], q[1] + 3.2); g.lineTo(q[0] - 3.2, q[1]); g.closePath(); g.stroke(); }
      else { g.fillStyle = bad ? '#c00000' : '#333'; g.globalAlpha = bad ? .9 : .55; g.beginPath(); g.arc(q[0], q[1], bad ? 2.4 : 1.9, 0, 7); g.fill(); g.globalAlpha = 1; }
    });
  }
  if (TR.ss) series(D.sv, '#222', false); if (D.hasOurs) series(D.ov, '#1f6fbf', true);
  if (TR.hover != null && TR.hover < R.length) { var hx = X(R[TR.hover].x); g.strokeStyle = '#d33'; g.lineWidth = 1; g.beginPath(); g.moveTo(hx, padT); g.lineTo(hx, H - padB); g.stroke(); }
  g.strokeStyle = '#999'; g.lineWidth = 1; g.strokeRect(padL - .5, padT - .5, W - padL - padR + 1, H - padT - padB + 1);
  g.fillStyle = '#555'; g.font = '9px Arial'; g.textBaseline = 'middle'; g.fillText(hi.toFixed(3), padL + 2, padT + 5); g.fillText(lo.toFixed(3), padL + 2, H - padB - 5);
}
function trNearest(e) {
  var cvEl = e.target.closest ? e.target.closest('.cv') : null; if (!cvEl || !TR.R) return -1;
  var r = cvEl.getBoundingClientRect(), padL = 8, padR = 8, x0 = TR.x[0], x1 = TR.x[1], xv = x0 + (e.clientX - r.left - padL) / (r.width - padL - padR) * (x1 - x0), best = 0, bd = 1e30;
  TR.R.forEach(function (rw, i) { var d = Math.abs(rw.x - xv); if (d < bd) { bd = d; best = i; } }); return best;
}
function trWire() {
  var box = $('tr-panels');
  box.addEventListener('mousemove', function (e) {
    var best = trNearest(e); if (best < 0) { $('tip').style.display = 'none'; return; }
    TR.hover = best; trDrawAll(); var rw = TR.R[best], P = DB.parts[TR.part];
    var h = '<b>' + rw.ts.replace('T', ' ') + '</b><br><span class="dim">' + esc(rw.c) + '</span>';
    Array.prototype.forEach.call(box.querySelectorAll('.panel'), function (pp) { if (!pp._d) return; var t = pp._d.t, ti = P.tools.indexOf(t), v = rw.v[ti], o = rw.o && rw.o[t] != null ? rw.o[t] : null, L = pp._d.L; h += '<br>' + t + ': ' + (v == null ? '-' : '<b' + ((v < L.lo - 1e-9 || v > L.hi + 1e-9) ? ' class="bad"' : '') + '>' + v.toFixed(3) + '</b>') + (o != null && TR.so ? ' &nbsp;<span style="color:#1f6fbf">ours ' + o.toFixed(3) + '</span>' : ''); });
    var tip = $('tip'); tip.innerHTML = h; tip.style.display = 'block'; var tx = e.clientX + 14, ty = e.clientY + 10; if (tx + 300 > innerWidth) tx = e.clientX - 310; if (ty + tip.offsetHeight > innerHeight) ty = innerHeight - tip.offsetHeight - 4; tip.style.left = tx + 'px'; tip.style.top = ty + 'px';
  });
  box.addEventListener('mouseleave', function () { TR.hover = null; $('tip').style.display = 'none'; trDrawAll(); });
  box.addEventListener('click', function (e) { var b = trNearest(e); if (b >= 0) openReport(TR.R[b].id); });
  function grp(id, key) { Array.prototype.forEach.call($(id).querySelectorAll('button'), function (b) { b.onclick = function () { Array.prototype.forEach.call($(id).querySelectorAll('button'), function (x) { x.className = ''; }); b.className = 'on'; TR[key] = b.getAttribute('data-v'); renderTrends(); }; }); }
  grp('tr-xm', 'xm'); grp('tr-rg', 'rg');
  $('tr-dimbtn').onclick = function (e) { e.stopPropagation(); var p = $('tr-pop'); p.style.display = p.style.display === 'block' ? 'none' : 'block'; };
  $('tr-pop').onclick = function (e) { e.stopPropagation(); };
  document.addEventListener('click', function () { $('tr-pop').style.display = 'none'; });
  $('tr-ma').onchange = function () { TR.ma = +this.value; renderTrends(); };
  $('tr-flt').oninput = function () { TR.flt = this.value.toLowerCase(); renderTrends(); };
  $('tr-line').onchange = function () { TR.line = this.value; renderTrends(); };
  $('tr-so').onchange = function () { TR.so = this.checked; renderTrends(); };
  $('tr-ss').onchange = function () { TR.ss = this.checked; renderTrends(); };
  $('tr-print').onclick = function () { printView('Trends ' + TR.part); };
  window.addEventListener('resize', trDrawAll);
}
