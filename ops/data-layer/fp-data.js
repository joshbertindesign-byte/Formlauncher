/* fp-data.js - the shared data layer for the terminal pages and agents (Supabase behind it).
 *
 * What it does, in plain words:
 *   - addEntry(obj)  writes the entry to this PC's own disk first (the outbox), then sends it in a batch. Sending the same
 *                    entry twice does nothing on the server, so a retry can never double-count.
 *   - entries(stream) returns everything this PC holds for a stream (its own and other terminals'), from the local copy.
 *   - pull(stream)   fetches only rows newer than the last pull and merges them into the local copy.
 *   - getDoc(key)    returns a shared document; asks the server only "has it changed since <time>?" (an empty answer when not).
 *   - putDoc(k, v)   (host / planner / admin) writes a shared document, skipping the write when the value has not changed.
 *   - heartbeat()    reports this device's health, only when something changed (or every 15 minutes).
 *   - every byte sent and received is counted by kind; meterReport() gives the totals.
 * The device's sign-in comes from window.FP_DEVICE (a local file next to the pages, never in the repo or the zip).
 * No plant data lives in this file. Works in the browser (IndexedDB) and in node (memory store) for tests.
 */
(function (root) {
  'use strict';
  var BUCKETS = ['outbox', 'sent', 'failed', 'entries', 'docs', 'meta', 'racks'];
  var VERSION = '0.1';
  var OVERLAP_MS = 15000;   // a pull re-asks for the last 15 s so a row that committed late is not missed; duplicates are merged by key

  // ---------- local stores ----------
  function memoryStore() {
    var m = {}; BUCKETS.forEach(function (b) { m[b] = new Map(); });
    return {
      get: async function (b, k) { return m[b].has(k) ? m[b].get(k) : undefined; },
      put: async function (b, k, v) { m[b].set(k, JSON.parse(JSON.stringify(v))); },
      putMany: async function (b, pairs) { pairs.forEach(function (p) { m[b].set(p[0], JSON.parse(JSON.stringify(p[1]))); }); },
      del: async function (b, k) { m[b].delete(k); },
      all: async function (b) { return Array.from(m[b].values()).map(function (v) { return JSON.parse(JSON.stringify(v)); }); }
    };
  }
  function idbStore() {
    var dbp = null;
    function open() { return dbp || (dbp = new Promise(function (ok, no) { var q = indexedDB.open('fp-data', 2); q.onupgradeneeded = function () { BUCKETS.forEach(function (b) { if (!q.result.objectStoreNames.contains(b)) q.result.createObjectStore(b); }); }; q.onsuccess = function () { ok(q.result); }; q.onerror = function () { no(q.error); }; })); }
    async function tx(b, mode, fn) { var d = await open(); return new Promise(function (ok, no) { var t = d.transaction(b, mode), r = fn(t.objectStore(b)); t.oncomplete = function () { ok(r && 'result' in r ? r.result : undefined); }; t.onerror = function () { no(t.error); }; t.onabort = function () { no(t.error || new Error('local store aborted')); }; }); }
    return {
      get: function (b, k) { return tx(b, 'readonly', function (s) { return s.get(k); }); },
      put: function (b, k, v) { return tx(b, 'readwrite', function (s) { return s.put(v, k); }); },
      putMany: function (b, pairs) { return tx(b, 'readwrite', function (s) { pairs.forEach(function (p) { s.put(p[1], p[0]); }); }); },
      del: function (b, k) { return tx(b, 'readwrite', function (s) { return s.delete(k); }); },
      all: function (b) { return tx(b, 'readonly', function (s) { return s.getAll(); }); }
    };
  }

  // ---------- small helpers ----------
  function pad(n, w) { return String(n).padStart(w || 2, '0'); }
  function stamp(d) { return d.getFullYear() + pad(d.getMonth() + 1) + pad(d.getDate()) + pad(d.getHours()) + pad(d.getMinutes()) + pad(d.getSeconds()); }
  function toIso(s) { var d = s ? new Date(s) : new Date(); return isNaN(d) ? new Date().toISOString() : d.toISOString(); }  // a time with no zone is read as this PC's local time
  function hash(str) { var h = 5381; for (var i = 0; i < str.length; i++) h = ((h * 33) ^ str.charCodeAt(i)) >>> 0; return h.toString(16); }
  function byteLen(s) { return s ? (typeof TextEncoder !== 'undefined' ? new TextEncoder().encode(s).length : s.length) : 0; }
  function dayKey(d) { return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()); }

  function create(opts) {
    var cfg = opts.config || {}, url = String(cfg.url || '').replace(/\/$/, ''), key = cfg.key, term = cfg.term || 'DEV-????';
    var store = opts.store || (typeof indexedDB !== 'undefined' ? idbStore() : memoryStore());
    var doFetch = opts.fetch || (typeof fetch !== 'undefined' ? fetch.bind(root) : null);
    var now = opts.now || function () { return Date.now(); };
    var session = null, lastError = '', online = true, lastPullAt = 0, lastFlushAt = 0, flushing = null, lock = Promise.resolve(), held = {};   // held: outbox ids the server refused (403) > the time they may be tried again
    var meter = { day: dayKey(new Date(now())), kinds: {} }, meterDirty = 0;
    var streams = opts.streams || ['shift'];

    // ----- byte counting -----
    function count(kind, sent, recv) {
      var d = dayKey(new Date(now())); if (d !== meter.day) { rollMeter(); }
      var k = meter.kinds[kind] || (meter.kinds[kind] = { sent: 0, recv: 0, calls: 0 }); k.sent += sent; k.recv += recv; k.calls++; meterDirty++;
    }
    function rollMeter() { var old = meter; meter = { day: dayKey(new Date(now())), kinds: {} }; store.put('meta', 'meter-' + old.day, old).catch(function () { }); }
    async function saveMeter() { if (!meterDirty) return; meterDirty = 0; try { await store.put('meta', 'meter-' + meter.day, meter); } catch (_) { } }
    async function loadMeter() { try { var m = await store.get('meta', 'meter-' + meter.day); if (m && m.kinds) { Object.keys(m.kinds).forEach(function (k) { var a = meter.kinds[k] || (meter.kinds[k] = { sent: 0, recv: 0, calls: 0 }); a.sent += m.kinds[k].sent; a.recv += m.kinds[k].recv; a.calls += m.kinds[k].calls; }); } } catch (_) { } }
    function meterReport() { var t = { sent: 0, recv: 0, calls: 0 }; Object.keys(meter.kinds).forEach(function (k) { t.sent += meter.kinds[k].sent; t.recv += meter.kinds[k].recv; t.calls += meter.kinds[k].calls; }); return { day: meter.day, kinds: JSON.parse(JSON.stringify(meter.kinds)), total: t }; }

    // ----- one http call (counted) -----
    async function http(kind, method, path, o) {
      o = o || {}; var headers = Object.assign({ apikey: key }, o.headers || {}), body = o.body == null ? null : (typeof o.body === 'string' ? o.body : JSON.stringify(o.body));
      if (body != null && !headers['Content-Type']) headers['Content-Type'] = 'application/json';
      var res, text = '';
      try {
        var ctl = typeof AbortController !== 'undefined' ? new AbortController() : null, to = ctl ? setTimeout(function () { ctl.abort(); }, o.timeoutMs || 25000) : null;
        res = await doFetch(url + path, { method: method, headers: headers, body: body, signal: ctl ? ctl.signal : undefined, cache: 'no-store' });
        text = await res.text(); if (to) clearTimeout(to);
      } catch (e) { online = false; lastError = 'offline: ' + (e && e.message || e); var err = new Error(lastError); err.offline = true; count(kind, byteLen(body) + path.length, 0); throw err; }
      online = true; count(kind, byteLen(body) + path.length, byteLen(text));
      return { status: res.status, text: text, json: function () { try { return JSON.parse(text); } catch (_) { return null; } } };
    }

    // ----- sign-in (password once; afterwards the refresh token) -----
    async function token(force) {
      if (!force && session && session.exp - 60000 > now()) return session.token;
      var stored = await store.get('meta', 'refresh'), r = null;
      if (stored) { r = await http('auth', 'POST', '/auth/v1/token?grant_type=refresh_token', { body: { refresh_token: stored } }); if (r.status !== 200) r = null; }
      if (!r) { if (!cfg.email || !cfg.password) throw new Error('no sign-in saved on this device'); r = await http('auth', 'POST', '/auth/v1/token?grant_type=password', { body: { email: cfg.email, password: cfg.password } }); }
      if (r.status !== 200) { lastError = 'sign-in failed (' + r.status + ')'; throw new Error(lastError); }
      var j = r.json(); session = { token: j.access_token, exp: now() + (j.expires_in || 3600) * 1000 }; if (j.refresh_token) await store.put('meta', 'refresh', j.refresh_token); return session.token;
    }
    async function api(kind, method, path, o) {   // authorised call; one retry after a fresh sign-in when the token is refused
      o = o || {}; var t = await token(false), r = await http(kind, method, path, Object.assign({}, o, { headers: Object.assign({ Authorization: 'Bearer ' + t }, o.headers || {}) }));
      if (r.status === 401) { t = await token(true); r = await http(kind, method, path, Object.assign({}, o, { headers: Object.assign({ Authorization: 'Bearer ' + t }, o.headers || {}) })); }
      return r;
    }

    // ----- entries -----
    function serial(fn) { var p = lock.then(fn, fn); lock = p.catch(function () { }); return p; }
    async function nextId(d) { var n = ((await store.get('meta', 'seq')) || 0) + 1; await store.put('meta', 'seq', n); return term + '-' + stamp(d) + '-' + pad(n, 5); }
    function rowOf(obj) { return { id: obj.id, stream: obj.stream || 'shift', term: obj.term || term, kind: obj.t || obj.kind || null, line: obj.line || null, shift_id: obj.shiftId || null, run_id: obj.runId || null, at: toIso(obj.at), payload: obj }; }
    async function addEntry(obj, stream) {
      return serial(async function () {
        var o = Object.assign({}, obj); o.term = o.term || term; var d = new Date(now()); o.id = o.id || await nextId(d); o.at = o.at || d.toISOString();
        var row = rowOf(Object.assign(o, { stream: stream || obj.stream || 'shift' })); delete o.stream;
        var cached = { id: row.id, stream: row.stream, at: row.at, payload: o, pending: true };
        await store.put('outbox', row.id, row); await store.put('entries', row.id, cached);
        flush().catch(function () { }); return o;   // the call returns once it is safe on this PC's disk
      });
    }
    async function entries(stream) {
      var all = await store.all('entries'); stream = stream || 'shift';
      return all.filter(function (e) { return e.stream === stream; }).sort(function (a, b) { return a.at < b.at ? -1 : a.at > b.at ? 1 : a.id < b.id ? -1 : a.id > b.id ? 1 : 0; }).map(function (e) { return e.payload; });
    }
    async function getEntry(stream, id) {   // ONE entry by its id (a photo, say), without downloading the rest of its stream
      var have = await store.get('entries', id); if (have) return have.payload;
      var r = await api('entries', 'GET', '/rest/v1/entries?id=eq.' + encodeURIComponent(id) + '&stream=eq.' + encodeURIComponent(stream || 'shift') + '&select=id,at,payload');
      if (r.status !== 200) { lastError = 'entry not read (' + r.status + ')'; throw new Error(lastError); }
      var x = (r.json() || [])[0]; if (!x) return null;
      await store.put('entries', x.id, { id: x.id, stream: stream || 'shift', at: x.at, payload: x.payload }); return x.payload;
    }
    async function flush() {
      if (flushing) return flushing;
      flushing = (async function () {
        try {
          var rows = (await store.all('outbox')).filter(function (x) { return !(held[x.id] > now()); }); if (!rows.length) { return { sent: 0, pending: (await store.all('outbox')).length }; }
          rows.sort(function (a, b) { return a.id < b.id ? -1 : 1; }); var sent = 0;
          for (var i = 0; i < rows.length; i += 100) { sent += await sendBatch(rows.slice(i, i + 100)); }
          lastFlushAt = now(); await saveMeter();
          return { sent: sent, pending: (await store.all('outbox')).length };
        } catch (e) { return { sent: 0, pending: (await store.all('outbox')).length, error: e.message }; }
        finally { flushing = null; }
      })();
      return flushing;
    }
    async function sendBatch(batch) {
      var r = await api('entries', 'POST', '/rest/v1/entries', { headers: { Prefer: 'resolution=ignore-duplicates,return=minimal' }, body: batch });
      if (r.status >= 200 && r.status < 300) { await confirm(batch); return batch.length; }
      if (r.status === 401 || r.status === 429 || r.status >= 500) { lastError = 'entries not accepted yet (' + r.status + ')'; throw new Error(lastError); }
      if (r.status === 403 && batch.length === 1) {   // refused for this sign-in: it STAYS in the outbox (nothing is dropped), rests 10 minutes, and no longer holds the entries behind it back
        held[batch[0].id] = now() + 600000; lastError = 'an entry was refused (403); it stays in the outbox and is tried again later'; return 0;
      }
      if (batch.length > 1) { var n = 0; for (var i = 0; i < batch.length; i++) n += await sendBatch([batch[i]]); return n; }   // one bad row must not hold the others back
      await store.put('failed', batch[0].id, { row: batch[0], status: r.status, why: r.text.slice(0, 300), at: new Date(now()).toISOString() }); await store.del('outbox', batch[0].id);
      lastError = 'one entry was rejected (' + r.status + ') and kept in the failed list'; return 0;
    }
    async function confirm(batch) {   // the server has them: leave the outbox, keep a copy for 30 days
      var at = new Date(now()).toISOString(); await store.putMany('sent', batch.map(function (b) { return [b.id, { id: b.id, at: b.at, sentAt: at, row: b }]; }));
      for (var i = 0; i < batch.length; i++) { await store.del('outbox', batch[i].id); var e = await store.get('entries', batch[i].id); if (e) { delete e.pending; await store.put('entries', e.id, e); } }
    }
    async function pull(stream) {
      stream = stream || 'shift'; var ck = 'cursor-' + stream, cursor = await store.get('meta', ck), total = 0, since;
      since = cursor ? new Date(Date.parse(cursor) - OVERLAP_MS).toISOString() : new Date(now() - 45 * 86400000).toISOString();   // overlap a few seconds; duplicates are merged by id
      var maxSeen = cursor || '';
      for (;;) {
        var q = '/rest/v1/entries?stream=eq.' + encodeURIComponent(stream) + '&received_at=gte.' + encodeURIComponent(since) + '&order=received_at.asc,id.asc&limit=1000&select=id,at,payload,received_at', r = await api('entries', 'GET', q);
        if (r.status !== 200) { lastError = 'pull failed (' + r.status + ')'; throw new Error(lastError); }
        var rows = r.json() || [], pairs = [];
        for (var i = 0; i < rows.length; i++) { var x = rows[i], have = await store.get('entries', x.id); if (!have || have.pending) { pairs.push([x.id, { id: x.id, stream: stream, at: x.at, payload: x.payload }]); if (!have) total++; } if (x.received_at > maxSeen) maxSeen = x.received_at; }
        if (pairs.length) await store.putMany('entries', pairs);
        if (rows.length < 1000) break; since = rows[rows.length - 1].received_at;
      }
      if (maxSeen) await store.put('meta', ck, maxSeen); lastPullAt = now(); await saveMeter(); return total;
    }

    // ----- shared documents -----
    async function getDoc(k, o) {
      o = o || {}; var c = await store.get('docs', k);
      if (c && o.maxAgeMs && now() - c.checkedAt < o.maxAgeMs) return c.value;
      var q = '/rest/v1/documents?key=eq.' + encodeURIComponent(k) + (c && c.updatedAt ? '&updated_at=gt.' + encodeURIComponent(c.updatedAt) : '') + '&select=value,updated_at';
      try {
        var r = await api('documents', 'GET', q);
        if (r.status !== 200) { lastError = 'document ' + k + ' (' + r.status + ')'; return c ? c.value : null; }
        var rows = r.json() || [];
        if (rows.length) { c = { value: rows[0].value, updatedAt: rows[0].updated_at, checkedAt: now() }; await store.put('docs', k, c); }
        else if (c) { c.checkedAt = now(); await store.put('docs', k, c); }
        return c ? c.value : null;
      } catch (e) { return c ? c.value : null; }   // offline: the last copy this PC saw
    }
    async function putDoc(k, value) {
      var json = JSON.stringify(value), h = hash(json), last = await store.get('meta', 'put-' + k);
      if (last === h) return { skipped: true };   // unchanged since the last write from this PC
      var r = await api('documents', 'POST', '/rest/v1/documents', { headers: { Prefer: 'resolution=merge-duplicates,return=minimal' }, body: { key: k, value: value, updated_by: cfg.email || term } });
      if (r.status < 200 || r.status >= 300) { lastError = 'document write refused (' + r.status + ')'; throw new Error(lastError); }
      await store.put('meta', 'put-' + k, h); await store.put('docs', k, { value: value, updatedAt: null, checkedAt: now() }); await saveMeter(); return { skipped: false };
    }

    // Write a document ONLY if nobody else has written it since it was read here. okToReplace(value on the server now, or null) decides
    // whether this write may go ahead at all; the write itself then names the exact version it read, so of two PCs writing at the same
    // moment the database accepts one and the other is told. Returns { conflict: false } or { conflict: true, value: what is there now }.
    async function putDocIf(k, value, okToReplace) {
      var q = '/rest/v1/documents?key=eq.' + encodeURIComponent(k), r = await api('documents', 'GET', q + '&select=value,updated_at');
      if (r.status !== 200) { lastError = 'document ' + k + ' (' + r.status + ')'; throw new Error(lastError); }
      var row = (r.json() || [])[0] || null;
      if (okToReplace && !okToReplace(row ? row.value : null)) return { conflict: true, value: row ? row.value : null };
      var body = { value: value, updated_by: cfg.email || term }, w;
      if (row) w = await api('documents', 'PATCH', q + '&updated_at=eq.' + encodeURIComponent(row.updated_at), { headers: { Prefer: 'return=representation' }, body: body });
      else w = await api('documents', 'POST', '/rest/v1/documents', { headers: { Prefer: 'resolution=ignore-duplicates,return=representation' }, body: Object.assign({ key: k }, body) });
      if (w.status < 200 || w.status >= 300) { lastError = 'document write refused (' + w.status + ')'; throw new Error(lastError); }
      if (!(w.json() || []).length) {   // nothing was written: someone else got there between the read and the write
        var again = await api('documents', 'GET', q + '&select=value'), now2 = (again.status === 200 && (again.json() || [])[0]) || null;
        return { conflict: true, value: now2 ? now2.value : null };
      }
      await store.put('meta', 'put-' + k, hash(JSON.stringify(value))); await store.put('docs', k, { value: value, updatedAt: null, checkedAt: now() }); await saveMeter(); return { conflict: false };
    }

    // ----- racks: one row per rack on the server; this PC holds a copy and asks only for rows changed since its last check -----
    var RACK_MAP = { serial: 'serial', number: 'number', length: 'length', colour: 'colour', pieces: 'pieces', at: 'at', location: 'location', tab: 'tab', counted: 'counted', doomed: 'doomed', doom_reason: 'doomReason', line: 'line', ws: 'ws', ws_status: 'wsStatus', reprint_of: 'reprintOf', reprint_state: 'reprintState', scanned: 'scanned' };
    function rackOf(r) { var o = {}; Object.keys(RACK_MAP).forEach(function (c) { var v = r[c]; o[RACK_MAP[c]] = v == null ? (c === 'pieces' ? 0 : (c === 'counted' || c === 'doomed') ? false : '') : v; }); return o; }
    var rackPolls = 0, RACK_COLS = Object.keys(RACK_MAP).join(',');
    async function fetchRacks(extraQuery) {
      var out = [], from = '';
      for (;;) {
        var r = await api('racks', 'GET', '/rest/v1/racks?order=updated_at.asc,serial.asc&limit=1000&select=' + RACK_COLS + ',updated_at' + extraQuery + from);
        if (r.status !== 200) { lastError = 'racks pull failed (' + r.status + ')'; throw new Error(lastError); }
        var rows = r.json() || []; out = out.concat(rows); if (rows.length < 1000) return out; from = '&updated_at=gt.' + encodeURIComponent(rows[rows.length - 1].updated_at);
        extraQuery = extraQuery.replace(/&updated_at=gt\.[^&]*/, '');
      }
    }
    async function pullRacks(o) {
      // Normal poll: rows strictly newer than the last one held (an unchanged answer is "[]", about 2 bytes of body).
      // Sweep (every 10th poll): list serial + time for the last 2 minutes, then download only racks that differ from the local copy,
      // which catches a row that committed late without re-downloading a cluster of unchanged ones.
      rackPolls++; var cursor = await store.get('meta', 'cursor-racks'), maxSeen = cursor || '', total = 0, rows, pairs = [];
      if (cursor) { rows = await fetchRacks('&updated_at=gt.' + encodeURIComponent(cursor)); }
      else { rows = await fetchRacks(''); }
      rows.forEach(function (x) { var rk = rackOf(x); rk._u = x.updated_at; pairs.push([x.serial, rk]); if (x.updated_at > maxSeen) maxSeen = x.updated_at; });
      if (pairs.length) { await store.putMany('racks', pairs); total += pairs.length; }
      if (cursor && ((o && o.sweep) || rackPolls % 10 === 0)) {
        var since = new Date(Date.parse(cursor) - 120000).toISOString(), r = await api('racks', 'GET', '/rest/v1/racks?select=serial,updated_at&updated_at=gt.' + encodeURIComponent(since) + '&limit=1000');
        if (r.status === 200) {
          var list = r.json() || [], need = [];
          for (var i = 0; i < list.length; i++) { var have = await store.get('racks', list[i].serial); if (!have || have._u !== list[i].updated_at) need.push(list[i].serial); }
          for (var j = 0; j < need.length; j += 100) {
            var rr = await api('racks', 'GET', '/rest/v1/racks?select=' + RACK_COLS + ',updated_at&serial=in.(' + need.slice(j, j + 100).map(encodeURIComponent).join(',') + ')'), got = (rr.status === 200 && rr.json()) || [], ps = [];
            got.forEach(function (x) { var rk = rackOf(x); rk._u = x.updated_at; ps.push([x.serial, rk]); if (x.updated_at > maxSeen) maxSeen = x.updated_at; }); if (ps.length) { await store.putMany('racks', ps); total += ps.length; }
          }
        }
      }
      if (maxSeen) await store.put('meta', 'cursor-racks', maxSeen); await saveMeter(); return total;
    }
    async function getRacks() { return (await store.all('racks')).map(function (r) { var o = Object.assign({}, r); delete o._u; return o; }); }    async function getFeed() {   // the same shape the pages read from erp-feed.json: the feed's meta fields plus racks[]
      var meta = (await getDoc('erp-feed-meta')) || {}; return Object.assign({}, meta, { racks: await getRacks() });
    }
    // ----- site clock: ask the service what time it is (a few hundred bytes), hand the answer to fp-clock.js -----
    async function syncClock() {
      if (!root.FpClock || typeof performance === 'undefined') return null;
      try {
        var t0 = performance.now(), r = await api('clock', 'POST', '/rest/v1/rpc/fp_now', { body: {}, timeoutMs: 10000 }), t1 = performance.now();
        if (r.status < 200 || r.status >= 300) return null;   // the service has no fp_now yet: this PC keeps its own clock
        var j = r.json(); if (!j || typeof j.ms !== 'number' || t1 - t0 > 5000) return null;   // an answer that took over 5 s is not trusted
        root.FpClock.set(j.ms, (t0 + t1) / 2, j.tz); return root.FpClock.status();
      } catch (_) { return null; }
    }
    function clockInfo() { if (!root.FpClock) return {}; var s = root.FpClock.status(); return { clock: { synced: s.synced, tz: s.tz } }; }
    if (!opts.store && typeof window !== 'undefined' && root.FpClock) { setTimeout(function () { syncClock(); }, 0); setInterval(function () { syncClock(); }, 600000); if (typeof addEventListener !== 'undefined') addEventListener('online', function () { syncClock(); }); }

    // ----- heartbeat -----
    async function status() {
      var ob = (await store.all('outbox')).length, fl = (await store.all('failed')).length;
      return { term: term, online: online, pending: ob, failed: fl, lastError: lastError, lastPullAt: lastPullAt, lastFlushAt: lastFlushAt, version: VERSION };
    }
    async function heartbeat(extra, force) {
      var st = await status(), body = Object.assign({ pending: st.pending, failed: st.failed, online: st.online, lastError: st.lastError }, clockInfo(), extra || {}), h = hash(JSON.stringify(body)), last = await store.get('meta', 'hb'), t = now();
      if (!force && last && last.h === h && t - last.t < 15 * 60000) return { skipped: true };
      body.meter = meterReport();   // the byte totals change every call, so they ride along but do not by themselves trigger a send
      var r = await api('heartbeat', 'POST', '/rest/v1/heartbeats', { headers: { Prefer: 'resolution=merge-duplicates,return=minimal' }, body: { term: String(term).toLowerCase(), at: new Date(t).toISOString(), version: (opts.version || VERSION), status: body } });
      if (r.status < 200 || r.status >= 300) { lastError = 'heartbeat refused (' + r.status + ')'; throw new Error(lastError); }
      await store.put('meta', 'hb', { h: h, t: t }); await saveMeter(); return { skipped: false };
    }

    async function housekeeping() {   // sent copies stay 30 days; old meter days stay 40
      var cut = new Date(now() - 30 * 86400000).toISOString(), sent = await store.all('sent');
      for (var i = 0; i < sent.length; i++) if (sent[i].sentAt < cut) await store.del('sent', sent[i].id);
      var rc = new Date(now() - 23 * 86400000).toISOString().slice(0, 19), rks = await store.all('racks');
      for (var m = 0; m < rks.length; m++) if (rks[m].at && rks[m].at < rc) await store.del('racks', rks[m].serial);
      var ec = new Date(now() - 90 * 86400000).toISOString(), ents = await store.all('entries');
      for (var j = 0; j < ents.length; j++) if (ents[j].at < ec && !ents[j].pending) await store.del('entries', ents[j].id);
    }

    function start() {   // browser use: keep sending, pulling and reporting by themselves
      loadMeter();
      var tick = function () { flush().catch(function () { }); }, ptick = function () { if (typeof document !== 'undefined' && document.hidden) return; streams.forEach(function (s) { pull(s).catch(function () { }); }); if (opts.racks) pullRacks().catch(function () { }); };
      setInterval(tick, 15000); setInterval(ptick, 30000); setInterval(function () { heartbeat().catch(function () { }); }, 300000); setInterval(function () { housekeeping().catch(function () { }); }, 6 * 3600000);
      if (typeof addEventListener !== 'undefined') addEventListener('online', tick); tick(); ptick();
    }
    // ----- plain read of rows this device's account may see (no local copy is kept): select('library_changes?select=...&order=at.desc') -----
    async function select(pathAndQuery) { var r = await api('rows', 'GET', '/rest/v1/' + pathAndQuery); if (r.status !== 200) throw new Error('read refused (' + r.status + ')'); return r.json(); }

    return { select: select, addEntry: addEntry, entries: entries, flush: flush, pull: pull, getEntry: getEntry, getDoc: getDoc, putDoc: putDoc, putDocIf: putDocIf, pullRacks: pullRacks, getRacks: getRacks, getFeed: getFeed, heartbeat: heartbeat, syncClock: syncClock, status: status, meterReport: meterReport, housekeeping: housekeeping, start: start, loadMeter: loadMeter, _store: store };
  }

  var api = { create: create, memoryStore: memoryStore, idbStore: idbStore, version: VERSION };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.FpData = api;
})(typeof window !== 'undefined' ? window : globalThis);
