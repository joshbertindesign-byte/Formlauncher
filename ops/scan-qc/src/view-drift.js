/* ---------- Drift watch: plain-language notes on where the numbers are heading ---------- */
var DR = { onlyPart: false, showNotes: false, res: null, ver: -1, sparks: [] };
function tstat(a, b) { var se = Math.sqrt(Math.pow(sdev(a), 2) / a.length + Math.pow(sdev(b), 2) / b.length); return se > 0 ? (mean(a) - mean(b)) / se : 0; }
function linreg(x, y) {
  var n = x.length, mx = mean(x), my = mean(y), sxx = 0, sxy = 0, i; for (i = 0; i < n; i++) { sxx += (x[i] - mx) * (x[i] - mx); sxy += (x[i] - mx) * (y[i] - my); }
  var b = sxx ? sxy / sxx : 0, a = my - b * mx, sse = 0; for (i = 0; i < n; i++) { var e = y[i] - (a + b * x[i]); sse += e * e; }
  var se = n > 2 && sxx ? Math.sqrt(sse / (n - 2) / sxx) : 0; return { a: a, b: b, sse: sse, t: se ? b / se : 0 };
}
function sseSplit(v, k) { var A = v.slice(0, k), B = v.slice(k), ma = mean(A), mb = mean(B), s = 0, i; for (i = 0; i < A.length; i++) s += Math.pow(A[i] - ma, 2); for (i = 0; i < B.length; i++) s += Math.pow(B[i] - mb, 2); return s; }
function findStep(v) { var n = v.length, best = null, k; for (k = 8; k <= n - 8; k++) { var t = tstat(v.slice(k), v.slice(0, k)); if (!best || Math.abs(t) > Math.abs(best.t)) best = { k: k, t: t, shift: mean(v.slice(k)) - mean(v.slice(0, k)) }; } return best; }
function toolLabel(p, t) { var n = itemName(p, t); return n ? n.toLowerCase() + ' (' + t + ')' : t; }
function dayTime(ts) { var d = new Date(ts + 'Z'), mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.getUTCMonth()]; return mo + ' ' + d.getUTCDate() + ' ' + ts.slice(11, 16); }
function cap(s) { return s.charAt(0).toUpperCase() + s.slice(1); }

function medianOf(a) { if (!a.length) return NaN; var b = a.slice().sort(function (x, y) { return x - y; }); return b[b.length >> 1]; }
function robustSd(a) { var m = medianOf(a), d = a.map(function (x) { return Math.abs(x - m); }); return medianOf(d) * 1.4826; }
function winsor(a) { var m = medianOf(a), s = robustSd(a) || sdev(a) || 1e-6; return a.map(function (x) { return Math.min(m + 6 * s, Math.max(m - 6 * s, x)); }); }

function analyzeSeries(S, L, p, t) {
  var out = [], band = L.hi - L.lo, n0 = S.length, endT = S[n0 - 1].t, name = cap(toolLabel(p, t));
  var Sw = S.filter(function (x) { return endT - x.t <= 5 * 864e5; }); if (Sw.length < 14) Sw = S.slice(-Math.min(n0, 24));
  var n = Sw.length, W = Sw.slice(-80), raw = W.map(function (x) { return x.v; }), v = winsor(raw), hrs = W.map(function (x) { return x.t / 36e5; });
  var nr = Math.min(20, Math.floor(n / 2)), Rraw = Sw.slice(-nr).map(function (x) { return x.v; }), Braw = Sw.slice(Math.max(0, n - nr - 60), n - nr).map(function (x) { return x.v; });
  var all = winsor(Sw.map(function (x) { return x.v; })), R = all.slice(-nr), B = all.slice(Math.max(0, n - nr - 60), n - nr);
  var mR = mean(Rraw), mB = mean(Braw), spark = { vals: S.slice(-60).map(function (x) { return x.v; }), lo: L.lo, hi: L.hi, mark: -1 };
  function push(sev, score, text, kind, short) { out.push({ sev: sev, score: score, text: text, kind: kind, short: short || t, spark: spark, tool: t }); }
  var st = findStep(v), moved = false, outside = function (x) { return x < L.lo - 1e-9 || x > L.hi + 1e-9; };
  // ramp: only over the last two days, where the scans are close together
  var W2 = S.filter(function (x) { return endT - x.t <= 48 * 36e5; }).slice(-30), lin = null, ramp = false;
  if (W2.length >= 14) { var h2 = W2.map(function (x) { return x.t / 36e5; }), v2 = winsor(W2.map(function (x) { return x.v; })); lin = linreg(h2, v2); lin.span = h2[h2.length - 1] - h2[0]; lin.total = lin.b * lin.span; ramp = lin.span >= 3 && Math.abs(lin.t) > 5 && Math.abs(lin.total) > .15 * band; lin.h2 = h2; lin.v2 = v2; }
  if (st && Math.abs(st.t) > 6 && Math.abs(st.shift) > .12 * band && Math.abs(st.shift) > 1.5 * Math.sqrt(sseSplit(v, st.k) / v.length) && !(ramp && lin.sse < .8 * sseSplit(lin.v2, Math.min(lin.v2.length - 8, Math.max(8, lin.v2.length >> 1))))) {
    var after = mean(v.slice(st.k)), before = mean(v.slice(0, st.k)), ageH = (endT - W[st.k].t) / 36e5, towards = st.shift > 0 ? L.hi - after : after - L.lo, frac = Math.abs(st.shift) / band;
    var sev = (towards < .1 * band || after < L.lo || after > L.hi) ? 2 : (ageH < 36 ? 1 : 0);
    spark.mark = Math.max(0, spark.vals.length - (v.length - st.k));
    push(sev, frac + (sev ? 1 : 0), name + ' ' + (st.shift > 0 ? 'jumped up' : 'dropped') + ' by ' + fmt(Math.abs(st.shift)) + ' in at about ' + dayTime(W[st.k].ts) + ' and has stayed there (before ' + fmt(before) + ', since ' + fmt(after) + '; limits ' + fmt(L.lo) + '\u2013' + fmt(L.hi) + '). That is ' + Math.round(frac * 100) + '% of the tolerance band' + (sev === 2 ? ', and it is now ' + (after < L.lo || after > L.hi ? 'outside' : 'close to') + ' the limit' : '') + '.', 'step'); moved = true;
  } else if (ramp) {
    var nowFit = lin.a + lin.b * lin.h2[lin.h2.length - 1], lim = lin.b > 0 ? L.hi : L.lo, toLim = (lim - nowFit) / lin.b, sev2 = (toLim > 0 && toLim <= 8) ? 2 : ((toLim > 0 && toLim <= 48) ? 1 : 0);
    push(sev2, Math.abs(lin.total) / band + (sev2 ? 1 : 0), name + ' is ' + (lin.b > 0 ? 'creeping up' : 'sliding down') + ': about ' + fmt(Math.abs(lin.total)) + ' in over the last ' + dur(lin.span) + ' (' + fmt(Math.abs(lin.b), 4) + ' in per hour)' + (toLim > 0 && toLim <= 72 ? '. At this pace it reaches the ' + (lin.b > 0 ? 'upper' : 'lower') + ' limit (' + fmt(lim) + ') in about ' + dur(toLim) : (toLim <= 0 ? '. It is already past the ' + (lin.b > 0 ? 'upper' : 'lower') + ' limit' : '')) + '.', 'ramp'); moved = true;
  } else {
    var z = tstat(R, B), sh = mean(R) - mean(B);
    if (B.length >= 10 && Math.abs(z) > 3.5 && Math.abs(sh) > .12 * band) { push(Math.abs(sh) > .3 * band ? 1 : 0, Math.abs(sh) / band, name + ' is averaging ' + fmt(Math.abs(sh)) + ' in ' + (sh > 0 ? 'higher' : 'lower') + ' over the last ' + nr + ' scans than over the ' + B.length + ' before (now ' + fmt(mean(R)) + ', before ' + fmt(mean(B)) + '; ' + Math.round(Math.abs(sh) / band * 100) + '% of the tolerance band).', 'level'); moved = true; }
  }
  // limits: one statement per series
  var fR = Rraw.filter(outside).length, fB = Braw.filter(outside).length, fAll = S.filter(function (x) { return outside(x.v); }).length / n0;
  if (fR / nr >= .3 && Braw.length >= 10 && fB / Braw.length < .15) push(2, 3 + fR / nr, name + ' has started failing: ' + fR + ' of the last ' + nr + ' scans are out of limit (before: ' + fB + ' of ' + Braw.length + ').', 'fail', t + ' ' + fR + '/' + nr);
  else if (fAll >= .5 && fR / nr >= .5 && (!Braw.length || fB / Braw.length >= .4)) push(1, 1.5, name + ' fails on ' + Math.round(fAll * 100) + '% of all scans (' + fR + ' of the last ' + nr + '). It has been like this from the start, so this looks like a steady offset (setup or limit) rather than drift.', 'chronic', t + ' ' + Math.round(fAll * 100) + '%');
  else if (medianOf(Rraw) < L.lo || medianOf(Rraw) > L.hi) push(2, 2.5, name + ' is averaging ' + fmt(mR) + ', which is ' + (mR > L.hi ? 'above the upper' : 'below the lower') + ' limit (' + fmt(mR > L.hi ? L.hi : L.lo) + '). ' + fR + ' of the last ' + nr + ' scans fail.', 'out', t + ' ' + fmt(mR) + ' vs ' + fmt(mR > L.hi ? L.hi : L.lo));
  else if (Math.min(L.hi - mR, mR - L.lo) < .1 * band && !moved) push(1, 1, name + ' is running close to the ' + (L.hi - mR < mR - L.lo ? 'upper' : 'lower') + ' limit: average ' + fmt(mR) + ' against ' + fmt(L.hi - mR < mR - L.lo ? L.hi : L.lo) + '.', 'near');
  // scatter, from the robust spread so one stray reading does not count
  if (Braw.length >= 10) { var sR = robustSd(Rraw), sB = robustSd(Braw); if (sB > 0 && sR / sB > 1.7 && sR > .04 * band) push(1, Math.min(sR / sB, 8) / 2, name + ' is more scattered than before: scan-to-scan spread is ' + (sR / sB > 8 ? 'far' : (sR / sB).toFixed(1) + ' times') + ' larger (now \u00b1' + fmt(sR, 4) + ' in).', 'spread', t + (sR / sB > 8 ? '' : ' \u00d7' + (sR / sB).toFixed(1))); }
  // stray readings
  var mm = medianOf(Rraw), sAll = Math.max(robustSd(Sw.map(function (x) { return x.v; })), .03 * band), strays = Sw.slice(-nr).filter(function (x) { return Math.abs(x.v - mm) > 8 * sAll && Math.abs(x.v - mm) > .4 * band; });
  if (strays.length) push(strays.length >= 3 ? 1 : 0, strays.length / 4, name + ': ' + strays.length + ' of the last ' + nr + ' readings are far from the rest (for example ' + fmt(strays[strays.length - 1].v) + ' at ' + dayTime(strays[strays.length - 1].ts) + ', typical ' + fmt(mm) + '). Often a part lying crooked, a dirty scan or a wrong part name.', 'stray', t + ' ' + strays.length);
  return out;
}
// several findings of the same plain kind on one card become one line
var KIND_HEAD = { chronic: 'Fail on most scans (a steady offset, setup or limit, rather than drift): ', out: 'Average outside the limit: ', fail: 'Started failing: ', near: 'Running close to a limit: ', spread: 'More scattered than before: ', stray: 'Stray readings: ' };
function collapse(c) {
  var by = {}, rest = [];
  c.f.forEach(function (f) { if (KIND_HEAD[f.kind]) (by[f.kind] = by[f.kind] || []).push(f); else rest.push(f); });
  Object.keys(by).forEach(function (k) {
    var a = by[k]; if (a.length === 1) { rest.push(a[0]); return; }
    var sev = Math.max.apply(0, a.map(function (x) { return x.sev; })), sc = Math.max.apply(0, a.map(function (x) { return x.score; }));
    rest.push({ sev: sev, score: sc + a.length / 10, kind: k, tool: a[0].tool, spark: a[0].spark, text: KIND_HEAD[k] + a.slice(0, 6).map(function (x) { return x.short; }).join('; ') + (a.length > 6 ? ' and ' + (a.length - 6) + ' more' : '') + '.' });
  });
  c.f = rest;
}
function driftCompute() {
  var res = { cards: {}, steady: [], nSeries: 0, nParts: 0, idle: 0, thin: 0, newest: null, newestPart: null }, ref = 0;
  Object.keys(DB.parts).forEach(function (p) { var l = msOf(DB.parts[p].last); if (l > ref) { ref = l; res.newest = DB.parts[p].last; res.newestPart = p; } });
  function card(p, line, label) { var k = p + '|' + line + '|' + (label || ''); return res.cards[k] || (res.cards[k] = { part: p, line: line, label: label || '', f: [], n: 0, last: '' }); }
  Object.keys(DB.parts).forEach(function (p) {
    if (DR.onlyPart && p !== APP.part) return;
    var P = DB.parts[p]; if (P.n < 14) { res.thin++; return; }
    var rows = partRows(p), groups = {};
    rows.forEach(function (r) { (groups[r.line] || (groups[r.line] = [])).push(r); });
    var active = false;
    Object.keys(groups).forEach(function (line) {
      var G = groups[line]; if (G.length < 14) return;
      if (ref - G[G.length - 1].t > 36 * 36e5) { res.idle++; return; }
      active = true; var c = card(p, line); c.n = G.length; c.last = G[G.length - 1].ts; var got = 0;
      P.tools.forEach(function (t, ti) {
        var S = G.filter(function (r) { return r.v[ti] != null; }).map(function (r) { return { t: r.t, ts: r.ts, v: r.v[ti] }; }); if (S.length < 14) return;
        res.nSeries++; var L = P.lim[t], fs = analyzeSeries(S, L, p, t); fs.forEach(function (f) { c.f.push(f); }); got += fs.length;
      });
    });
    if (active) res.nParts++;
    // lines against each other (last 3 days of that part)
    var lastT = msOf(P.last), lg = {};
    rows.forEach(function (r) { if (r.line && lastT - r.t < 3 * 864e5) (lg[r.line] || (lg[r.line] = [])).push(r); });
    var lines = Object.keys(lg).filter(function (l) { return lg[l].length >= 8; });
    if (lines.length >= 2) {
      var c2 = card(p, '', 'lines compared');
      P.tools.forEach(function (t, ti) {
        var L = P.lim[t], band = L.hi - L.lo, ms = lines.map(function (l) { return { l: l, m: mean(lg[l].filter(function (r) { return r.v[ti] != null; }).map(function (r) { return r.v[ti]; })), n: lg[l].length }; }).filter(function (x) { return !isNaN(x.m); });
        if (ms.length < 2) return; ms.sort(function (a, b) { return a.m - b.m; });
        var lo = ms[0], hi = ms[ms.length - 1], gap = hi.m - lo.m;
        if (gap > .3 * band) c2.f.push({ sev: gap > .5 * band ? 1 : 0, score: gap / band, kind: 'lines', tool: t, text: cap(toolLabel(p, t)) + ': line ' + lo.l + ' averages ' + fmt(gap) + ' in below line ' + hi.l + ' over the last 3 days (' + fmt(lo.m) + ' against ' + fmt(hi.m) + '; ' + Math.round(gap / band * 100) + '% of the tolerance band). Different lines are making different parts.', spark: null });
      });
      c2.n = lines.length; c2.last = P.last;
    }
    // our own measurement against the scanner
    if (PARTS[p] && PARTS[p].dims === 'v819') {
      var c3 = card(p, '', 'our check vs scanner');
      ['Dim01', 'Dim02', 'Dim03', 'Dim05'].forEach(function (t) {
        var ti = P.tools.indexOf(t); if (ti < 0) return;
        var D = rows.filter(function (r) { return r.o && r.o[t] != null && r.v[ti] != null; }).map(function (r) { return { t: r.t, v: r.o[t] - r.v[ti] }; }); if (D.length < 30) return;
        var nr = 20, R = D.slice(-nr).map(function (x) { return x.v; }), B = D.slice(Math.max(0, D.length - nr - 60), D.length - nr).map(function (x) { return x.v; }), z = tstat(R, B), sh = mean(R) - mean(B);
        if (Math.abs(z) > 3.5 && Math.abs(sh) > .0015) c3.f.push({ sev: 1, score: Math.abs(sh) * 200, kind: 'bias', tool: t, text: 'Our independent measure of ' + toolLabel(p, t) + ' has moved ' + sgn(sh, 4) + ' in against the scanner over the last ' + nr + ' scans (it was ' + sgn(mean(B), 4) + ', now ' + sgn(mean(R), 4) + '). One of the two is shifting: check the scanner glass, cleaning and calibration, or the part position.', spark: { vals: D.slice(-60).map(function (x) { return x.v; }), lo: null, hi: null, mark: -1 } });
      });
      c3.n = rows.filter(function (r) { return r.o; }).length; c3.last = P.last;
    }
  });
  // sort and split
  var cards = Object.keys(res.cards).map(function (k) { return res.cards[k]; });
  cards.forEach(collapse);
  cards.forEach(function (c) { c.f.sort(function (a, b) { return b.sev - a.sev || b.score - a.score; }); c.sev = c.f.length ? c.f[0].sev : -1; c.score = c.f.length ? c.f[0].score : 0; });
  res.attn = cards.filter(function (c) { return c.sev === 2; }).sort(function (a, b) { return b.score - a.score; });
  res.watch = cards.filter(function (c) { return c.sev === 1; }).sort(function (a, b) { return b.score - a.score; });
  res.notes = cards.filter(function (c) { return c.sev === 0; }).sort(function (a, b) { return b.score - a.score; });
  res.steady = cards.filter(function (c) { return c.sev === -1 && !c.label; });
  return res;
}

function driftCard(c, cls) {
  var title = '<b>' + esc(c.part) + '</b>' + (c.label ? ' &middot; ' + esc(c.label) : (c.line ? ' &middot; line ' + esc(c.line) : ' &middot; line not noted')), top = c.f[0];
  var id = 'sp' + DR.sparks.length, h = '<div class="dcard ' + cls + '"><div class="dh">' + title + ' <span class="dim">' + (c.label === 'lines compared' ? c.n + ' lines' : c.n + ' scans') + ' &middot; latest ' + niceTs(c.last) + '</span></div><div class="drow">';
  var sp = null, i; for (i = 0; i < c.f.length; i++) if (c.f[i].spark) { sp = c.f[i]; break; }
  if (sp) { h += '<canvas id="' + id + '" class="spark" width="150" height="54"></canvas>'; DR.sparks.push([id, sp.spark]); }
  h += '<ul>'; c.f.slice(0, 5).forEach(function (f) { h += '<li class="s' + f.sev + '">' + esc(f.text) + '</li>'; }); if (c.f.length > 5) h += '<li class="dim">&hellip; and ' + (c.f.length - 5) + ' more</li>'; h += '</ul></div></div>';
  return h;
}
function drawSpark(id, S) {
  var cv = $(id); if (!cv) return; var g = cv.getContext('2d'), W = cv.width, H = cv.height, v = S.vals, lo = Infinity, hi = -Infinity;
  v.forEach(function (x) { if (x < lo) lo = x; if (x > hi) hi = x; }); if (S.lo != null) { lo = Math.min(lo, S.lo); hi = Math.max(hi, S.hi); } var pd = (hi - lo) * .1 || .001; lo -= pd; hi += pd;
  var X = function (i) { return 3 + i / Math.max(1, v.length - 1) * (W - 6); }, Y = function (x) { return 3 + (1 - (x - lo) / (hi - lo)) * (H - 6); };
  g.clearRect(0, 0, W, H); if (S.lo != null) { g.fillStyle = '#d6efdc'; g.fillRect(0, Y(S.hi), W, Y(S.lo) - Y(S.hi)); } else { g.strokeStyle = '#6aa57d'; g.beginPath(); g.moveTo(0, Y(0)); g.lineTo(W, Y(0)); g.stroke(); }
  if (S.mark >= 0) { g.strokeStyle = '#a40000'; g.setLineDash([3, 3]); g.beginPath(); g.moveTo(X(S.mark), 0); g.lineTo(X(S.mark), H); g.stroke(); g.setLineDash([]); }
  g.strokeStyle = '#222'; g.lineWidth = 1.2; g.beginPath(); v.forEach(function (x, i) { if (i) g.lineTo(X(i), Y(x)); else g.moveTo(X(i), Y(x)); }); g.stroke();
  v.forEach(function (x, i) { var bad = S.lo != null && (x < S.lo - 1e-9 || x > S.hi + 1e-9); g.fillStyle = bad ? '#c00000' : '#444'; g.beginPath(); g.arc(X(i), Y(x), bad ? 2.3 : 1.5, 0, 7); g.fill(); });
}
function renderDrift() {
  var res = driftCompute(); DR.res = res; DR.sparks = [];
  var tot = res.attn.length + res.watch.length, h = '';
  var head = res.nSeries ? '<b>' + res.attn.length + '</b> need attention &middot; <b>' + res.watch.length + '</b> to keep an eye on &middot; <b>' + res.notes.length + '</b> notes &middot; <b>' + res.steady.length + '</b> steady' : 'Not enough data yet';
  $('dr-sum').innerHTML = head + '<span class="dim"> &nbsp;&middot;&nbsp; ' + res.nSeries + ' measurement series on ' + res.nParts + ' active part' + (res.nParts === 1 ? '' : 's') + (res.newest ? ' &middot; newest scan ' + esc(res.newestPart) + ' ' + niceTs(res.newest) + ' (' + ago(nowClock() - msOf(res.newest)) + ')' : '') + (res.idle ? ' &middot; ' + res.idle + ' idle line group' + (res.idle > 1 ? 's' : '') + ' skipped' : '') + '</span>';
  if (res.attn.length) { h += '<div class="dsec s2">Needs attention</div><div class="dgrid">'; res.attn.forEach(function (c) { h += driftCard(c, 'c2'); }); h += '</div>'; }
  if (res.watch.length) { h += '<div class="dsec s1">Keep an eye on</div><div class="dgrid">'; res.watch.forEach(function (c) { h += driftCard(c, 'c1'); }); h += '</div>'; }
  if (!tot) h += '<div class="dok"><b>Nothing is drifting.</b> The latest 20 scans of every active measurement sit where the 60 before them did, away from the limits.</div>';
  if (DR.showNotes && res.notes.length) { h += '<div class="dsec s0">Notes</div><div class="dgrid">'; res.notes.forEach(function (c) { h += driftCard(c, 'c0'); }); h += '</div>'; }
  if (res.steady.length) h += '<div class="dsteady"><b>Steady:</b> ' + res.steady.map(function (c) { return esc(c.part) + (c.line ? ' ' + esc(c.line) : ''); }).join(', ') + '</div>';
  $('dr-body').innerHTML = h;
  $('dr-notes').textContent = (DR.showNotes ? 'Hide' : 'Show') + ' notes (' + res.notes.length + ')'; $('dr-notes').style.display = res.notes.length ? '' : 'none';
  DR.sparks.forEach(function (s) { drawSpark(s[0], s[1]); });
}
function drWire() {
  $('dr-only').onchange = function () { DR.onlyPart = this.checked; renderDrift(); };
  $('dr-notes').onclick = function () { DR.showNotes = !DR.showNotes; renderDrift(); };
  $('dr-print').onclick = function () { printView('Scan Watch drift watch ' + new Date().toISOString().slice(0, 16).replace('T', ' ')); };
}
