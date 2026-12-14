/* fp-sources.js - the data reader for forms. One way to ask for "the racks", "the people", "the parts", "the entries another form saved",
 * so a form links to data that already exists instead of recording it a second time.
 *
 * A SOURCE is a named, keyed list of rows. This file holds the built-in ones (racks, people, needs, parts, lines, shifts) and reads
 * extra ones that a form declares (def.sources): the entries another form saved, or a list inside a shared document.
 * Sources are READ ONLY. A form that wants to "update" a rack saves its own entry that holds the rack's key (as the Shift sheet's
 * rack-claim does); the reader then shows the latest entry per key (latest:true), which is how "where did the last step leave it" works.
 *
 *   var R = FpSources.create(L, { sources: def.sources });   // L = the data layer (fp-data.js) or the demo layer
 *   await R.rows('racks', { where: [{ f: 'line', op: 'eq', v: '$values.line' }], scope: { values: {...} }, sort: [{ f: 'at', dir: 'desc' }], limit: 50 })
 *   await R.get('racks', '501')            // by key, exactly (case and a leading FP are forgiven)
 *   await R.find('racks', 'V816 white')    // exact key first, then every word must appear in the search columns
 *   R.describe('racks')                    // { label, key, fields, title, search } for the editor and the pick list
 * Every call returns { rows|row, error } and never throws: an unreadable source gives an empty list and an error sentence.
 * No screen code here.
 */
(function (root) {
  'use strict';
  var T = function (n, l, t) { return { name: n, label: l, type: t || 'text' }; };
  var PURE = (typeof require === 'function' && typeof module !== 'undefined') ? require('./fp-shift-pure.js') : root.FpShiftPure;
  var CHECKED = [T('confirmed', 'Last confirmed', 'datetime'), T('confirmedBy', 'Confirmed by'), T('notes', 'Last notes')];
  var BUILTIN = {
    racks: { label: 'Racks (from the ERP)', type: 'racks', key: ['serial'], title: ['serial', 'number', 'colour'], search: ['serial', 'number', 'colour', 'location', 'line'],
      fields: [T('serial', 'Serial'), T('number', 'Part'), T('length', 'Length'), T('colour', 'Colour'), T('pieces', 'Pieces', 'number'), T('at', 'Made at', 'datetime'), T('location', 'Location'), T('line', 'Line'), T('ws', 'Workstation'), T('wsStatus', 'W/S status'), T('counted', 'Counted', 'yesno'), T('doomed', 'Scrapped', 'yesno'), T('doomReason', 'Scrap reason'), T('scanned', 'Scanned')] },
    people: { label: 'People', type: 'doc', doc: 'operators', path: 'operators', shape: 'map', keyName: 'id', key: ['id'], title: ['id', 'name'], search: ['id', 'name'],
      fields: [T('id', 'ID'), T('name', 'Name'), T('role', 'Role')] },
    needs: { label: 'Needs (schedule)', type: 'doc', doc: 'schedule', path: 'needs', shape: 'array', key: ['line', 'priority'], title: ['line', 'number', 'colour'], search: ['line', 'number', 'colour'],
      fields: [T('line', 'Line'), T('priority', 'Order', 'number'), T('number', 'Part'), T('length', 'Length'), T('colour', 'Colour'), T('cuts', 'Cuts', 'number')] },
    parts: { label: 'Parts', type: 'parts', key: ['part'], title: ['part'], search: ['part'], fields: [T('part', 'Part'), T('lbft', 'Nominal lb/ft', 'number'), T('min', 'Lowest weight', 'number'), T('max', 'Highest weight', 'number')] },
    lines: { label: 'Lines', type: 'lines', key: ['line'], title: ['line'], search: ['line'], fields: [T('line', 'Line')] },
    // Two living lists (owner, 14 Dec 2026). Each row also carries when it was last confirmed and the last note, taken from the saved entries
    // of its check form (stream def.checks; a row of that form names the rack in the look-up question called "rack").
    hold: { label: 'Racks on QC hold (from the ERP)', type: 'checked', doc: 'qc-hold', checks: 'form:qc-hold', key: ['serial'], title: ['serial', 'name', 'colour'], search: ['serial', 'number', 'name', 'colour'],
      fields: [T('serial', 'Serial'), T('number', 'Part no.'), T('name', 'Part'), T('length', 'Length'), T('colour', 'Colour'), T('pieces', 'Pieces', 'number'), T('since', 'In the ERP since', 'datetime')].concat(CHECKED) },
    partials: { label: 'Partial racks (from the Shift sheet)', type: 'checked', base: 'partials', checks: 'form:partial-racks', dropGone: true, key: ['id'], title: ['number', 'length', 'colour'], search: ['number', 'colour', 'line'],
      fields: [T('id', 'Record'), T('line', 'Line'), T('number', 'Part'), T('length', 'Length'), T('colour', 'Colour'), T('pieces', 'Pieces', 'number'), T('why', 'Why'), T('at', 'Since', 'datetime'), T('waiting', 'Next shift decides', 'yesno')].concat(CHECKED) },
    shifts: { label: 'Shifts', type: 'doc', doc: 'config', path: 'shifts', shape: 'array', key: ['name'], title: ['name'], search: ['name'], fields: [T('name', 'Name'), T('start', 'Starts', 'time'), T('end', 'Ends', 'time')] }
  };
  var OPS = ['eq', 'ne', 'in', 'nin', 'gt', 'gte', 'lt', 'lte', 'contains', 'starts', 'empty', 'notempty', 'yes', 'no'];
  var OP_TEXT = { eq: 'is', ne: 'is not', in: 'is one of', nin: 'is none of', gt: 'is above', gte: 'is at least', lt: 'is below', lte: 'is at most', contains: 'contains', starts: 'starts with', empty: 'is empty', notempty: 'is filled in', yes: 'is yes', no: 'is no' };

  var blank = function (v) { return v == null || (typeof v === 'string' && v.trim() === '') || (Array.isArray(v) && !v.length); };
  var lc = function (v) { return String(v == null ? '' : v).trim().toLowerCase(); };
  var isNum = function (v) { return typeof v === 'number' ? isFinite(v) : (typeof v === 'string' && /^\s*-?\d+(\.\d+)?\s*$/.test(v)); };
  function cmp(a, b) { if (isNum(a) && isNum(b)) return +a - +b; var x = lc(a), y = lc(b); return x < y ? -1 : x > y ? 1 : 0; }
  function truthy(v) { return v === true || /^(yes|true|1|y)$/i.test(String(v == null ? '' : v).trim()); }
  function listOf(v) { return Array.isArray(v) ? v : String(v == null ? '' : v).split(',').map(function (s) { return s.trim(); }).filter(Boolean); }
  function pathGet(o, p) { var cur = o; String(p).split('.').forEach(function (k) { cur = cur == null ? undefined : cur[k]; }); return cur; }

  // ---------- conditions ----------
  function test(row, c) {
    var a = row[c.f], op = c.op || 'eq', v = c.v;
    switch (op) {
      case 'eq': return lc(a) === lc(v) || (isNum(a) && isNum(v) && +a === +v);
      case 'ne': return !(lc(a) === lc(v) || (isNum(a) && isNum(v) && +a === +v));
      case 'in': return listOf(v).some(function (x) { return lc(x) === lc(a); });
      case 'nin': return !listOf(v).some(function (x) { return lc(x) === lc(a); });
      case 'gt': return !blank(a) && cmp(a, v) > 0;
      case 'gte': return !blank(a) && cmp(a, v) >= 0;
      case 'lt': return !blank(a) && cmp(a, v) < 0;
      case 'lte': return !blank(a) && cmp(a, v) <= 0;
      case 'contains': return lc(a).indexOf(lc(v)) >= 0;
      case 'starts': return lc(a).indexOf(lc(v)) === 0;
      case 'empty': return blank(a);
      case 'notempty': return !blank(a);
      case 'yes': return truthy(a);
      case 'no': return !truthy(a);
    }
    return true;
  }
  // "$values.line" in a condition means "what the form has in the line field"; a record picked by a lookup field stands for its key
  function resolveWhere(where, scope) {
    var out = [], none = false;
    (where || []).forEach(function (c) {
      if (!c || !c.f) return;
      var k = Object.assign({}, c), v = c.v;
      if (typeof v === 'string' && v.charAt(0) === '$') {
        var r = pathGet(scope || {}, v.slice(1));
        if (r && typeof r === 'object' && !Array.isArray(r)) r = r.key != null ? r.key : (r.id != null ? r.id : r.label);
        if (blank(r)) { if (c.ifBlank === 'skip') return; none = true; return; }
        k.v = r;
      }
      out.push(k);
    });
    return { where: out, none: none };
  }
  function matches(row, where) { for (var i = 0; i < where.length; i++) if (!test(row, where[i])) return false; return true; }
  function sortRows(rows, sort) {
    if (!sort || !sort.length) return rows;
    return rows.map(function (r, i) { return [r, i]; }).sort(function (p, q) {
      for (var i = 0; i < sort.length; i++) { var s = sort[i], d = cmp(p[0][s.f], q[0][s.f]); if (blank(p[0][s.f]) !== blank(q[0][s.f])) d = blank(p[0][s.f]) ? 1 : -1; else if (s.dir === 'desc') d = -d; if (d) return d; }
      return p[1] - q[1];
    }).map(function (p) { return p[0]; });
  }

  // ---------- keys ----------
  var keyList = function (def) { return Array.isArray(def.key) ? def.key : (def.key ? [def.key] : []); };
  function keyOfRow(def, row) { var ks = keyList(def); if (!ks.length) return ''; return ks.map(function (k) { return String(row[k] == null ? '' : row[k]).trim(); }).join('|'); }
  var normKey = function (k) { return lc(k); };
  var stripFp = function (k) { return /^fp./i.test(String(k).trim()) ? String(k).trim().slice(2) : String(k).trim(); };

  // ---------- reading one source ----------
  function pick(row, def) { if (!def.fields || !def.fields.length || def.open) return row; var o = {}; def.fields.forEach(function (f) { if (f.name in row) o[f.name] = row[f.name]; }); return o; }
  // the newest check of each rack: when, by whom, whether it was still there, and the newest note that says something
  function lastChecks(entries) {
    var by = {}; (entries || []).slice().sort(function (a, b) { return String(a.at || '') < String(b.at || '') ? -1 : 1; }).forEach(function (e) {
      var x = e.x || {}, k = x.rack == null ? '' : String(x.rack).trim(); if (!k) return; var c = by[k] || (by[k] = { notes: '' });
      c.at = e.at || ''; c.by = e.operatorName || e.operatorId || ''; c.still = x.still === 'No' || x.still === false ? false : true; if (x.notes != null && String(x.notes).trim()) c.notes = String(x.notes).trim();
    });
    return by;
  }
  async function pullOnce(L, stream) { if (!L.pull) return; var tag = 'pulled|' + stream, t = Date.now(); if (!loadRows.last) loadRows.last = {}; if (loadRows.last[tag] && t - loadRows.last[tag] <= 15000) return; loadRows.last[tag] = t; await Promise.race([L.pull(stream), new Promise(function (ok) { setTimeout(ok, 4000); })]).catch(function () { }); }
  async function loadRows(L, def, name) {
    if (def.type === 'checked') {
      var base;
      if (def.base === 'partials') { if (!PURE) throw new Error('the Shift sheet rules are not loaded on this page'); await pullOnce(L, 'shift'); base = PURE.openPartials((await L.entries('shift')) || []); }
      else { var hd = await L.getDoc(def.doc, { maxAgeMs: 20000 }); if (!hd || !Array.isArray(hd.racks)) throw new Error('the list has not arrived from the host PC yet'); base = hd.racks; }
      await pullOnce(L, def.checks); var ch = lastChecks((await L.entries(def.checks)) || []), kn = keyList(def)[0];
      return base.map(function (r) { var c = ch[String(r[kn])] || {}; return { r: pick(Object.assign({}, r, { confirmed: c.at || '', confirmedBy: c.by || '', notes: c.notes || '' }), def), gone: c.still === false }; }).filter(function (o) { return !(def.dropGone && o.gone); }).map(function (o) { return o.r; });
    }
    if (def.type === 'racks') {
      if (L.pullRacks) { var tn = Date.now(); if (!loadRows.rk || tn - loadRows.rk > 20000) { loadRows.rk = tn; await Promise.race([L.pullRacks(), new Promise(function (ok) { setTimeout(ok, 4000); })]).catch(function () { }); } }   // this PC keeps its own copy; ask the server only for what changed
      var rk = L.getRacks ? await L.getRacks() : (((L.getFeed ? await L.getFeed() : {}) || {}).racks || []);
      return (rk || []).map(function (r) { return pick(r, def); });
    }
    if (def.type === 'parts') {
      var needs = ((await L.getDoc('schedule', { maxAgeMs: 20000 })) || {}).needs || [], pw = (await L.getDoc('profile-weights', { maxAgeMs: 60000 })) || {}, by = {};
      needs.forEach(function (n) { if (n.number) by[n.number] = by[n.number] || { part: n.number }; });
      Object.keys(pw.plants || {}).forEach(function (pl) { var ps = (pw.plants[pl] || {}).parts || {}; Object.keys(ps).forEach(function (p) { var w = ps[p] || {}; by[p] = Object.assign(by[p] || { part: p }, { lbft: w.lbft, min: w.min, max: w.max }); }); });
      return Object.keys(by).sort().map(function (k) { return by[k]; });
    }
    if (def.type === 'lines') {
      var nd = ((await L.getDoc('schedule', { maxAgeMs: 20000 })) || {}).needs || [], seen = {};
      nd.forEach(function (n) { if (n.line) seen[n.line] = 1; });
      return Object.keys(seen).sort(function (a, b) { return a.localeCompare(b, undefined, { numeric: true }); }).map(function (l) { return { line: l }; });
    }
    if (def.type === 'doc') {
      var doc = await L.getDoc(def.doc, { maxAgeMs: 20000 }), at = def.path ? pathGet(doc || {}, def.path) : doc, rows = [];
      if (def.shape === 'map') Object.keys(at || {}).forEach(function (k) { var v = at[k], r = v && typeof v === 'object' ? Object.assign({}, v) : { value: v }; r[def.keyName || 'key'] = k; rows.push(pick(r, def)); });
      else (Array.isArray(at) ? at : []).forEach(function (r) { rows.push(pick(r && typeof r === 'object' ? r : { value: r }, def)); });
      return rows;
    }
    if (def.type === 'entries') {
      if (!def.stream) throw new Error('This source has no stream.');
      if (L.pull) { var tag = 'pulled|' + def.stream, t = Date.now(); if (!loadRows.last) loadRows.last = {}; if (!loadRows.last[tag] || t - loadRows.last[tag] > 15000) { loadRows.last[tag] = t; await Promise.race([L.pull(def.stream), new Promise(function (ok) { setTimeout(ok, 4000); })]).catch(function () { }); } }
      var es = (await L.entries(def.stream)) || [], out = [], kinds = def.entryKind ? listOf(def.entryKind) : null;
      es.forEach(function (e, i) {
        var kind = e.t || e.kind; if (kinds && kinds.indexOf(kind) < 0) return;
        var r = Object.assign({}, e.x || {}, e); delete r.x; r._at = e.at || ''; r._id = e.id; r._i = i; r._by = e.operatorName || e.operatorId || ''; out.push(r);
      });
      if (def.latest !== false && keyList(def).length) { var last = {}; out.forEach(function (r) { var k = normKey(keyOfRow(def, r)); if (!k) return; if (!last[k] || String(r._at) >= String(last[k]._at)) last[k] = r; }); out = out.filter(function (r) { var k = normKey(keyOfRow(def, r)); return !k || last[k] === r; }); }
      return out;
    }
    throw new Error('Unknown kind of source: ' + def.type + '.');
  }

  function create(L, o) {
    o = o || {}; var cacheMs = o.maxAgeMs == null ? 4000 : o.maxAgeMs, cache = {}, extra = {};
    Object.keys(o.sources || {}).forEach(function (n) { if (!BUILTIN[n]) extra[n] = o.sources[n]; });
    var defOf = function (n) { return BUILTIN[n] || extra[n] || null; };
    async function all(name) {
      var def = defOf(name); if (!def) return { rows: [], error: 'There is no data source called "' + name + '".' };
      var c = cache[name]; if (c && Date.now() - c.at < cacheMs) return c.res;
      var res; try { res = { rows: await loadRows(L, def, name), error: null }; } catch (e) { res = { rows: [], error: 'Could not read ' + (def.label || name) + ': ' + (e && e.message || e) }; if (c && c.res.rows.length) res.rows = c.res.rows; }
      cache[name] = { at: Date.now(), res: res }; return res;
    }
    function describe(name) {
      var d = defOf(name); if (!d) return null;
      var fields = (d.fields || []).slice(); if (d.type === 'entries') { ['_at', '_by'].forEach(function (k) { if (!fields.some(function (f) { return f.name === k; })) fields.push(T(k, k === '_at' ? 'Saved at' : 'Saved by', k === '_at' ? 'datetime' : 'text')); }); }
      return { name: name, label: d.label || name, type: d.type, key: keyList(d), fields: fields, title: d.title || keyList(d), search: d.search || keyList(d), latest: d.latest !== false, builtin: !!BUILTIN[name] };
    }
    async function rows(name, q) {
      q = q || {}; var r = await all(name); if (!defOf(name)) return r;
      var w = resolveWhere(q.where, q.scope); if (w.none) return { rows: [], error: r.error, waiting: true };
      var out = r.rows.filter(function (x) { return matches(x, w.where); }); out = sortRows(out, q.sort); var total = out.length; if (q.limit) out = out.slice(0, q.limit);
      return { rows: out.map(function (x) { return withKey(name, x); }), total: total, error: r.error };
    }
    function withKey(name, x) { var d = defOf(name), y = Object.assign({}, x); y._key = keyOfRow(d, x); return y; }
    async function get(name, key, q) {
      var d = defOf(name); if (!d) return { row: null, error: 'There is no data source called "' + name + '".' };
      var r = await all(name), k = String(key == null ? '' : key).trim(); if (!k) return { row: null, error: r.error };
      var w = resolveWhere((q || {}).where, (q || {}).scope), pool = w.none ? [] : r.rows.filter(function (x) { return matches(x, w.where); });
      var hit = null; [normKey(k), normKey(stripFp(k))].forEach(function (kk) { if (!hit) hit = pool.filter(function (x) { return normKey(keyOfRow(d, x)) === kk; }).pop() || null; });
      return { row: hit ? withKey(name, hit) : null, error: r.error, outside: !hit && !w.none && r.rows.some(function (x) { return normKey(keyOfRow(d, x)) === normKey(k); }) };
    }
    async function find(name, text, q) {
      var d = defOf(name); if (!d) return { rows: [], error: 'There is no data source called "' + name + '".' };
      var base = await rows(name, Object.assign({}, q, { limit: 0 })), t = lc(text), words = t.split(/\s+/).filter(Boolean), cols = d.search || keyList(d);
      if (!words.length) return { rows: (base.rows || []).slice(0, (q || {}).limit || 50), total: (base.rows || []).length, error: base.error, waiting: base.waiting };
      var exact = [], rest = [];
      (base.rows || []).forEach(function (x) {
        if (normKey(x._key) === t || normKey(x._key) === normKey(stripFp(text))) { exact.push(x); return; }
        var hay = cols.map(function (c) { return lc(x[c]); }).join(' '); if (words.every(function (w) { return hay.indexOf(w) >= 0; })) rest.push(x);
      });
      var res = exact.concat(rest); return { rows: res.slice(0, (q || {}).limit || 50), total: res.length, error: base.error };
    }
    return { names: function () { return Object.keys(BUILTIN).concat(Object.keys(extra)); }, describe: describe, rows: rows, get: get, find: find, keyOf: function (name, row) { var d = defOf(name); return d ? keyOfRow(d, row) : ''; }, refresh: function () { cache = {}; } };
  }

  // for the editor (no data needed): what sources exist, and a "the entries another form saved" declaration from a form definition
  function catalogue(extra) {
    var names = Object.keys(BUILTIN).concat(Object.keys(extra || {}).filter(function (n) { return !BUILTIN[n]; }));
    return names.map(function (n) { var d = BUILTIN[n] || extra[n]; return { name: n, label: d.label || n, key: keyList(d), fields: d.fields || [], builtin: !!BUILTIN[n], type: d.type }; });
  }
  function entriesSourceOf(formDef, opts) {
    opts = opts || {}; var st = (formDef.stages || [])[0] || {}, fields = [T('operatorName', 'Saved by')], keyName = opts.key || '';
    (formDef.stages || []).forEach(function (s) { (s.fields || []).forEach(function (f) { if (f.custom && f.type !== 'note' && !fields.some(function (g) { return g.name === f.name; })) fields.push(T(f.name, f.label || f.name, f.type)); }); });
    return { type: 'entries', label: 'Entries of "' + (formDef.title || formDef.id) + '"', stream: formDef.stream, entryKind: opts.entryKind || (((st.saves || [])[0] || {}).t) || undefined, key: keyName ? [keyName] : [], latest: opts.latest !== false, fields: fields, title: keyName ? [keyName] : ['_at'], search: keyName ? [keyName] : [] };
  }
  var api = { create: create, catalogue: catalogue, entriesSourceOf: entriesSourceOf, test: test, matches: matches, resolveWhere: resolveWhere, sortRows: sortRows, OPS: OPS, OP_TEXT: OP_TEXT, BUILTIN: BUILTIN, keyOfRow: keyOfRow, lastChecks: lastChecks };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.FpSources = api;
})(typeof window !== 'undefined' ? window : globalThis);
