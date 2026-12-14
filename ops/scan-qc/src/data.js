/* ---------- data layer: folder source, CSV, cache, model, background analysis ---------- */
var ENGINE_VER = 1;
var $ = function (id) { return document.getElementById(id); };
var esc = function (s) { return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); };
var msOf = function (ts) { return Date.parse(ts + 'Z'); };         // timestamps are plant-local; treat as a plain clock
var nowClock = function () { return Date.now() - new Date().getTimezoneOffset() * 60000; };
function fmt(x, d) { return (x == null || isNaN(x)) ? '-' : x.toFixed(d == null ? 3 : d); }
function sgn(x, d) { return (x >= 0 ? '+' : '') + x.toFixed(d == null ? 3 : d); }
function mean(a) { var s = 0, i; for (i = 0; i < a.length; i++) s += a[i]; return a.length ? s / a.length : NaN; }
function sdev(a) { if (a.length < 2) return 0; var m = mean(a), s = 0, i; for (i = 0; i < a.length; i++) s += (a[i] - m) * (a[i] - m); return Math.sqrt(s / (a.length - 1)); }
function natTools(a, b) { var na = parseFloat((a.match(/\d+/) || [0])[0]), nb = parseFloat((b.match(/\d+/) || [0])[0]); return a.replace(/\d.*/, '') === b.replace(/\d.*/, '') ? na - nb : (a < b ? -1 : 1); }
function lineOf(c) { var m = /(?:^|[^A-Za-z0-9])L\s?([1-9])\s?([A-Da-d])?(?![A-Za-z0-9])/.exec(c || ''); return m ? ('L' + m[1] + (m[2] || '')).toUpperCase() : ''; }
function ago(ms) { var m = Math.round(ms / 60000); if (m < 1) return 'just now'; if (m < 90) return m + ' min ago'; var h = m / 60; if (h < 36) return Math.round(h) + ' h ago'; return Math.round(h / 24) + ' days ago'; }
function dur(h) { if (h < 1) return Math.round(h * 60) + ' min'; if (h < 48) return (h < 10 ? h.toFixed(1) : Math.round(h)) + ' h'; return Math.round(h / 24) + ' days'; }
function niceTs(ts) { return ts.slice(5, 10).replace('-', '/') + ' ' + ts.slice(11, 16); }

// ---- tiny CSV reader (quote aware)
function parseCSV(t) {
  var rows = [], row = [], f = '', q = false, i = 0, n = t.length, c;
  for (; i < n; i++) {
    c = t.charCodeAt(i);
    if (q) { if (c === 34) { if (t.charCodeAt(i + 1) === 34) { f += '"'; i++; } else q = false; } else f += t.charAt(i); }
    else if (c === 34) q = true;
    else if (c === 44) { row.push(f); f = ''; }
    else if (c === 10) { row.push(f); rows.push(row); row = []; f = ''; }
    else if (c !== 13) f += t.charAt(i);
  }
  if (f !== '' || row.length) { row.push(f); rows.push(row); }
  return rows;
}

// ---- local cache (IndexedDB); everything still works without it
var idbP = new Promise(function (res) {
  try {
    var r = indexedDB.open('scanqc', 1);
    r.onupgradeneeded = function () { ['kv', 'csv', 'an'].forEach(function (s) { r.result.createObjectStore(s); }); };
    r.onsuccess = function () { res(r.result); }; r.onerror = function () { res(null); };
  } catch (e) { res(null); }
});
// a get on a missing key answers nothing (it used to hand back the request object itself)
function idb(store, mode, fn) {
  return idbP.then(function (db) {
    if (!db) return null;
    return new Promise(function (res) { var tx = db.transaction(store, mode), out = fn(tx.objectStore(store)); tx.oncomplete = function () { res(out && out.readyState ? out.result : out); }; tx.onerror = function () { res(null); }; });
  });
}
var kvGet = function (k) { return idb('kv', 'readonly', function (s) { return s.get(k); }); };
var kvPut = function (k, v) { return idb('kv', 'readwrite', function (s) { s.put(v, k); }); };

// ---- sources: the data service (CloudSource) or, for testing, a web path
function HttpSource(base) {
  return {
    name: base,
    list: function () { return fetch(base).then(function (r) { return r.text(); }).then(function (t) { var o = [], re = /href="([^"]+)"/g, m; while ((m = re.exec(t))) { var n = decodeURIComponent(m[1]); if (n.slice(-1) !== '/') o.push(n); } return o; }); },
    read: function (n) { return fetch(base + encodeURIComponent(n)).then(function (r) { return r.arrayBuffer(); }); },
    text: function (n) { return fetch(base + encodeURIComponent(n)).then(function (r) { return r.text(); }); }
  };
}
// the scanner files straight from the cloud (the hub's own sign-in): no folder to choose, and new pictures and CSVs appear by themselves
function CloudSource(cfg) {
  var tok = '', exp = 0, rows = {}, last = 0, role = '', outbox = [], known = null, sending = false, store = null;   // store: the measurement CSVs already downloaded, kept in this browser (name -> {seq, text})
  async function head() {
    if (Date.now() > exp) {
      var r = await fetch(cfg.url + '/auth/v1/token?grant_type=password', { method: 'POST', headers: { apikey: cfg.key, 'Content-Type': 'application/json' }, body: JSON.stringify({ email: cfg.email, password: cfg.password }) });
      if (!r.ok) throw new Error('could not sign in to the service (' + r.status + ')');
      var j = await r.json(); tok = j.access_token; exp = Date.now() + (j.expires_in - 120) * 1000;
      try { role = JSON.parse(atob(tok.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))).app_metadata.fp_role || ''; } catch (e) { role = ''; }
    }
    return { apikey: cfg.key, Authorization: 'Bearer ' + tok };
  }
  // ---- trace once, share: the result of tracing a picture (about 4 KB) is kept on the service in the table scan_analysis (0021_scan_analysis.sql).
  // Every PC reads the results, so it does not have to download and trace the pictures itself. A PC whose sign-in may write scan data
  // (host, hub, scanner PC) adds the results it traced itself; a line or planner PC only reads, and traces just what nobody has shared yet.
  var mayShare = function () { return role === 'host' || role === 'admin' || role === 'scanner'; }, shareOff = false;
  function b64(u) { var t = '', i; for (i = 0; i < u.length; i++) t += String.fromCharCode(u[i]); return btoa(t); }
  function unb64(t) { var b = atob(t), u = new Uint8Array(b.length), i; for (i = 0; i < b.length; i++) u[i] = b.charCodeAt(i); return u; }
  async function knownNames() { if (!known) { try { known = (await kvGet('anshared')) || { seq: 0, names: {} }; } catch (e) { known = { seq: 0, names: {} }; } } return known; }
  async function pullShared() {   // only rows newer than the last one seen
    if (shareOff) return 0; var k = await knownNames(), n = 0;
    for (;;) {
      var r = await fetch(cfg.url + '/rest/v1/scan_analysis?seq=gt.' + k.seq + '&order=seq.asc&limit=200&select=seq,name,ver,rec', { headers: await head() });
      if (!r.ok) { shareOff = true; return n; }   // no such table on this service, or not allowed: carry on tracing here as before
      var got = await r.json();
      got.forEach(function (x) {
        k.seq = Math.max(k.seq, x.seq); if (x.ver !== ENGINE_VER || !x.rec) return; k.names[x.name] = 1;
        var rec = x.rec; if (rec.covB) { rec.cov = unb64(rec.covB); delete rec.covB; } rec.ver = x.ver;
        AN[x.name] = rec; idb('an', 'readwrite', function (st) { st.put(rec, x.name); }); n++;
      });
      if (got.length < 200) break;
    }
    try { await kvPut('anshared', k); } catch (e) { }
    if (mayShare()) Object.keys(AN).forEach(function (name) { if (!k.names[name] && AN[name].ver === ENGINE_VER && !AN[name].local) share(name, AN[name]); });   // results this PC traced before sharing existed
    flushShare(); return n;
  }
  function share(name, rec) { if (shareOff || !mayShare() || !rec) return; outbox.push([name, rec]); if (outbox.length >= 20) flushShare(); }
  async function flushShare() {
    if (sending || shareOff || !outbox.length) return; sending = true;
    try {
      while (outbox.length) {
        var batch = outbox.slice(0, 20), body = batch.map(function (b) { var o = Object.assign({}, b[1]); if (o.cov) { o.covB = b64(o.cov); delete o.cov; } delete o.ver; return { name: b[0], ver: b[1].ver, rec: o }; });
        var r = await fetch(cfg.url + '/rest/v1/scan_analysis', { method: 'POST', headers: Object.assign({ 'Content-Type': 'application/json', Prefer: 'return=minimal' }, await head()), body: JSON.stringify(body) });
        if (!r.ok) { if (r.status === 401 || r.status === 403 || r.status === 404) { shareOff = true; outbox = []; } break; }   // refused: stop sharing; anything else (network): keep them for the next try
        outbox.splice(0, batch.length); var k = await knownNames(); batch.forEach(function (b) { k.names[b[0]] = 1; }); try { await kvPut('anshared', k); } catch (e) { }
      }
    } catch (e) { }
    sending = false;
  }
  async function file(n) {
    var row = rows[n]; if (!row) throw new Error('file not listed: ' + n);
    var r = await fetch(cfg.url + '/storage/v1/object/authenticated/scanner/' + encodeURIComponent(row.path), { headers: await head() });
    if (!r.ok) throw new Error('download of ' + n + ' failed (' + r.status + ')');
    return r;
  }
  async function prefetch() {   // download the CSVs this PC has not seen yet, six at a time, and keep them: later opens are instant
    if (!store) { try { store = (await kvGet('cloudcsv')) || {}; } catch (e) { store = {}; } }
    var need = Object.keys(rows).filter(function (n) { return /\.csv$/i.test(n) && !(store[n] && store[n].seq === rows[n].seq); });
    if (!need.length) return;
    var done = 0, i = 0, total = need.length;
    async function worker() { while (i < need.length) { var n = need[i++]; try { var r = await file(n); store[n] = { seq: rows[n].seq, text: await r.text() }; } catch (e) { } done++; if (done % 10 === 0 || done === total) setStatus('Downloading scanner data ' + done + ' of ' + total + '...'); } }
    await Promise.all([worker(), worker(), worker(), worker(), worker(), worker()]);
    try { await kvPut('cloudcsv', store); } catch (e) { }
  }  return {
    name: 'the cloud',
    list: function () {
      return (async function () {
        for (;;) {   // only files newer than the last look
          var r = await fetch(cfg.url + '/rest/v1/scan_files?seq=gt.' + last + '&order=seq.asc&limit=1000&select=name,path,size,seq', { headers: await head() });
          if (!r.ok) throw new Error('could not list the scanner files (' + r.status + ')');
          var got = await r.json(); got.forEach(function (x) { rows[x.name] = x; last = Math.max(last, x.seq); });
          if (got.length < 1000) break;
        }
        await prefetch();
        return Object.keys(rows);
      })();
    },
    analysis: pullShared, share: share, flushShare: flushShare,
    read: function (n) { return file(n).then(function (r) { return r.arrayBuffer(); }); },
    text: function (n) { var c = store && store[n]; if (c && rows[n] && c.seq === rows[n].seq) return Promise.resolve(c.text); return file(n).then(function (r) { return r.text(); }); }
  };
}
// ---- model
var SRC = null, DB = { scans: {}, vals: {}, parts: {}, nScans: 0, nSamples: 0, version: 0 };
var AN = {};            // image file -> analysis record (V819 so far)
var CSVSEEN = {};       // csv name -> cached rows
var QUEUE = { running: false, total: 0, done: 0, failed: 0, cur: '' };
var warm = {};   // last good orientation per part

async function syncFolder(opts) {
  opts = opts || {};
  setStatus('Reading folder…');
  var names = await SRC.list(), csvs = names.filter(function (n) { return /^(samples|scans)-.*\.csv$/i.test(n); }).sort();
  var imgs = {}; names.forEach(function (n) { if (/\.png$/i.test(n)) imgs[n] = 1; });
  DB.images = imgs;
  var cached = await idb('csv', 'readonly', function (s) { return s.getAll(); }) || [];
  var cachedKeys = await idb('csv', 'readonly', function (s) { return s.getAllKeys(); }) || [];
  if (!Object.keys(CSVSEEN).length) cached.forEach(function (r, i) { CSVSEEN[cachedKeys[i]] = r; });
  var fresh = 0, newest = csvs.slice(-4), todo = csvs.filter(function (n) { return !CSVSEEN[n] || newest.indexOf(n) >= 0 && opts.again; });
  for (var i = 0; i < todo.length; i++) {
    var n = todo[i], t;
    try { t = await SRC.text(n); } catch (e) { continue; }
    var rows = parseCSV(t).slice(1), kind = /^samples/i.test(n) ? 's' : 'c', out = [];
    rows.forEach(function (r) { if (kind === 's') { if (r.length >= 12) out.push([r[1], r[2], r[4], r[5], r[6], r[7], r[9], r[10], r[11]]); } else if (r.length >= 8) out.push([r[0], r[1], r[3], r[6], r[7]]); });
    CSVSEEN[n] = { kind: kind, rows: out }; fresh++;
    (function (nn, rec) { idb('csv', 'readwrite', function (st) { st.put(rec, nn); }); })(n, CSVSEEN[n]);
    if (i % 25 === 0) { setStatus('Reading data files ' + (i + 1) + ' of ' + todo.length + '…'); await tick(); }
  }
  // drop cache entries for files that no longer exist
  Object.keys(CSVSEEN).forEach(function (n) { if (csvs.indexOf(n) < 0) delete CSVSEEN[n]; });
  var changed = rebuild(csvs);
  if (!changed && !fresh && !opts.force) return false;
  return true;
}
function rebuild(csvs) {
  var scans = {}, vals = {}, lims = {}, nS = 0;
  csvs.forEach(function (n) {
    var c = CSVSEEN[n]; if (!c) return;
    if (c.kind === 'c') c.rows.forEach(function (r) { scans[r[0]] = { id: r[0], part: r[1], ts: r[2], c: r[3] || '', image: r[4] || '', line: lineOf(r[3]) }; });
    else c.rows.forEach(function (r) {
      var o = vals[r[0]] || (vals[r[0]] = {});
      var a = r[4] === '' ? null : +r[4];
      o[r[2]] = { v: a, lo: r[6] === '' ? null : +r[6], hi: r[7] === '' ? null : +r[7], nom: r[5] === '' ? null : +r[5], pf: r[8] };
      nS++;
    });
  });
  var parts = {};
  Object.keys(scans).forEach(function (id) {
    var s = scans[id], v = vals[id]; if (!v) return;
    var P = parts[s.part] || (parts[s.part] = { name: s.part, ids: [], cnt: {}, lim: {} });
    P.ids.push(id);
    Object.keys(v).forEach(function (t) { if (/^Overlay/i.test(t)) return; P.cnt[t] = (P.cnt[t] || 0) + 1; var d = v[t]; if (d.lo != null && d.hi != null && (!P.lim[t] || s.ts >= P.lim[t].ts)) P.lim[t] = { lo: d.lo, hi: d.hi, nom: d.nom, ts: s.ts }; });
  });
  Object.keys(parts).forEach(function (p) {
    var P = parts[p]; P.ids.sort(function (a, b) { return scans[a].ts < scans[b].ts ? -1 : scans[a].ts > scans[b].ts ? 1 : 0; });
    P.n = P.ids.length;
    P.tools = Object.keys(P.cnt).filter(function (t) { return P.cnt[t] >= P.n * .5 && P.lim[t]; }).sort(natTools);
    P.last = scans[P.ids[P.n - 1]].ts;
  });
  var key = Object.keys(scans).length + '|' + nS + '|' + Object.keys(parts).map(function (p) { return p + parts[p].last; }).join(',');
  var changed = key !== DB.key;
  DB.scans = scans; DB.vals = vals; DB.parts = parts; DB.nScans = Object.keys(scans).length; DB.nSamples = nS; DB.key = key; if (changed) { DB.version++; rowCache = {}; }
  return changed;
}
var rowCache = {};
// rows of a part, oldest first, with scanner values by tool and (when analysed) our own
function partRows(p) {
  if (rowCache[p]) return rowCache[p];
  var P = DB.parts[p], out = [];
  if (!P) return [];
  P.ids.forEach(function (id) {
    var s = DB.scans[id], v = DB.vals[id], r = { id: id, ts: s.ts, t: msOf(s.ts), c: s.c, line: s.line, v: P.tools.map(function (t) { return v[t] ? v[t].v : null; }), o: null, an: null };
    var an = s.image && AN[s.image];
    if (an && an.ok && PARTS[p]) { r.an = an; if (PARTS[p].dims === 'v819' && an.F) r.o = QC.dimsV819(an.F, an.W); else if (PARTS[p].dimDefs && an.D) r.o = an.D; }
    out.push(r);
  });
  return rowCache[p] = out;
}

// ---- background analysis of scan pictures (parts that have a drawing outline)
function decodeGray(buf) {
  return createImageBitmap(new Blob([buf], { type: 'image/png' })).then(function (bmp) {
    var w = bmp.width, h = bmp.height, cv = (typeof OffscreenCanvas !== 'undefined') ? new OffscreenCanvas(w, h) : Object.assign(document.createElement('canvas'), { width: w, height: h });
    var g = cv.getContext('2d', { willReadFrequently: true }); g.drawImage(bmp, 0, 0); bmp.close && bmp.close();
    var d = g.getImageData(0, 0, w, h).data, gray = new Uint8Array(w * h), i;
    for (i = 0; i < gray.length; i++) gray[i] = d[i * 4];
    return { w: w, h: h, g: gray };
  });
}
var tick = function () { return new Promise(function (r) { setTimeout(r, 0); }); };
async function analyzeOne(part, image, store) {
  var buf = await SRC.read(image), im = await decodeGray(buf);
  var o = QC.analyze(PARTS[part], im.g, im.w, im.h, warm[part]);
  if (!o.rec) { var bad = { ok: false, why: o.why || 'no part found', ver: ENGINE_VER }; if (store) { AN[image] = bad; idb('an', 'readwrite', function (st) { st.put(bad, image); }); if (SRC && SRC.share) SRC.share(image, bad); } return { rec: bad }; }
  if (o.rec.ok) warm[part] = o.rec.th;
  o.rec.ver = ENGINE_VER;
  if (store) { AN[image] = o.rec; idb('an', 'readwrite', function (s) { s.put(o.rec, image); }); if (SRC && SRC.share) SRC.share(image, o.rec); }
  return o;
}
async function loadAnalysisCache() {
  var recs = await idb('an', 'readonly', function (s) { return s.getAll(); }) || [], keys = await idb('an', 'readonly', function (s) { return s.getAllKeys(); }) || [];
  recs.forEach(function (r, i) { if (r && r.ver === ENGINE_VER) AN[keys[i]] = r; });
}
// Comparing a scan picture with its outline is slow (seconds each) and only the Average overlay and the second-opinion values need it,
// so it is done ON DEMAND: only while the Average overlay is open, only for the part shown there, only for recent scans. Results are shared (scan_analysis).
var COMPARE_DAYS = 7;   // only pictures of scans from the last 7 days are compared with their outline (owner, 13 Dec 2026); older scans keep their measured values and can still be opened one at a time
function pending() {
  var list = [], since = Date.now() - new Date().getTimezoneOffset() * 60000 - COMPARE_DAYS * 86400000;   // scan times are plant-local, read as a plain clock (see msOf)
  if (APP.tab !== 'avg' || !APP.part) return list;
  Object.keys(PARTS).forEach(function (p) {
    if (p !== APP.part) return;
    var P = DB.parts[p]; if (!P) return;
    P.ids.slice().reverse().forEach(function (id) { var s = DB.scans[id]; if (s.image && msOf(s.ts) >= since && DB.images && DB.images[s.image] && (!AN[s.image] || (AN[s.image].ok && AN[s.image].cov && AN[s.image].cv !== 2) || (PARTS[p].dimDefs && AN[s.image].ok && AN[s.image].dv !== PARTS[p].dimVer))) list.push([p, s.image]); });
  });
  return list;
}
async function runQueue() {
  if (QUEUE.running) return;
  var list = pending(); if (!list.length) { QUEUE.total = QUEUE.done = 0; updateStatus(); return; }
  QUEUE.running = true; QUEUE.total = list.length; QUEUE.done = 0; QUEUE.failed = 0; var forPart = APP.part;
  for (var i = 0; i < list.length; i++) {
    if (APP.tab !== 'avg' || APP.part !== forPart) break;   // the user moved on: stop, what is done is kept
    QUEUE.cur = list[i][1];
    try { var o = await analyzeOne(list[i][0], list[i][1], true); if (!o.rec.ok) QUEUE.failed++; } catch (e) { QUEUE.failed++; AN[list[i][1]] = { ok: false, why: String(e), ver: ENGINE_VER, local: 1 }; }
    QUEUE.done = i + 1;
    if (i % 3 === 0) { updateStatus(); await tick(); }
    if (i % 12 === 11 || i === list.length - 1) { rowCache = {}; DB.version++; refreshActive(); }
  }
  QUEUE.running = false; if (SRC && SRC.flushShare) SRC.flushShare(); updateStatus(); refreshActive();
}
