/* fp-lookup-ui.js - the on-screen control for a "lookup" field, shared by form-page.html and form-runner.html.
 * The operator scans or types the key (Enter or leaving the box looks it up), or taps Pick and chooses from the filtered list
 * (search box, 7 rows a page, 48 px rows: no scrolling). The details of the chosen record are shown read-only; only its key is saved.
 *   var UI = FpLookupUI.create({ reader: FpSources.create(...), scope: () => ({ values: {...} }), onSet: (id, value) => {...} });
 *   html = UI.html(f, id, value)      id is the page's own field id ('v|name', 'r|A|name'); value is {raw,key,label,keep,row} or null
 *   UI.bind(document)                 once; handles typing, Enter, Pick and Clear
 * The page's onSet(id, value) stores the value; the control repaints its own details line (no page redraw, so focus stays).
 */
(function (root) {
  'use strict';
  var esc = function (s) { return String(s == null ? '' : s).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); };
  var blank = function (v) { return v == null || String(v).trim() === ''; };
  var PAGE = 7;
  function create(o) {
    var R = o.reader, fields = {}, timers = {}, ov = null;
    function labelOf(f, c) { var d = R.describe(f.source); var x = d && d.fields.filter(function (z) { return z.name === c; })[0]; return x ? x.label : c; }
    function fmt(v) { return v === true ? 'Yes' : v === false ? 'No' : String(v == null ? '' : v).replace('T', ' ').replace(/:\d\d$/, ''); }
    function titleOf(f, row) { var d = R.describe(f.source); return ((d && d.title) || []).map(function (c) { return row[c]; }).filter(function (x) { return !blank(x); }).map(fmt).join(' · '); }
    function pickShow(f, row) { var o2 = {}; (f.show || []).concat(f.keep || []).concat((f.fill || []).map(function (m) { return m.from; })).forEach(function (c) { if (c in row) o2[c] = row[c]; }); return o2; }
    function valueOf(f, row) { var keep = {}; (f.keep || []).forEach(function (c) { if (!blank(row[c])) keep[c] = row[c]; }); return { raw: row._key, key: row._key, label: titleOf(f, row), keep: keep, row: pickShow(f, row) }; }
    function infoHtml(f, v) {
      if (!v || !v.raw) return '';
      if (v.key == null) return '<span style="color:var(--bad,#b3261e)">' + esc(v.problem || ('"' + v.raw + '" was not found')) + '</span>';
      var bits = (f.show || []).filter(function (c) { return v.row && !blank(v.row[c]); }).map(function (c) { return '<span class="lkb"><span class="small">' + esc(labelOf(f, c)) + '</span> <b>' + esc(fmt(v.row[c])) + '</b></span>'; });
      return '<b>' + esc(v.label || v.key) + '</b>' + (bits.length ? ' &nbsp; ' + bits.join(' &nbsp; ') : '');
    }
    function html(f, id, v) {
      fields[id] = f;
      return '<span class="lk" data-lk-wrap="' + esc(id) + '"><span class="row"><input data-lk="' + esc(id) + '" autocomplete="off" inputmode="none" data-pad="abc" placeholder="scan or type" style="width:170px" value="' + esc(v && v.raw ? v.raw : '') + '">' +
        '<button type="button" data-lkpick="' + esc(id) + '">Pick&hellip;</button>' + (v && v.raw ? '<button type="button" class="sm" data-lkclear="' + esc(id) + '">Clear</button>' : '') + '</span>' +
        '<div class="lkinfo" data-lkinfo="' + esc(id) + '" style="font-size:15px;min-height:20px">' + infoHtml(f, v) + '</div></span>';
    }
    function paint(id, v) {
      var f = fields[id], i = document.querySelector('[data-lkinfo="' + id.replace(/"/g, '\\"') + '"]'), b = document.querySelector('[data-lk="' + id.replace(/"/g, '\\"') + '"]');
      if (i) i.innerHTML = infoHtml(f, v); if (b && v && v.key) b.value = v.key;
      var w = document.querySelector('[data-lk-wrap="' + id.replace(/"/g, '\\"') + '"]'), row = w && w.querySelector('.row'), has = row && row.querySelector('[data-lkclear]');
      if (row && v && v.raw && !has) { var c = document.createElement('button'); c.type = 'button'; c.className = 'sm'; c.dataset.lkclear = id; c.textContent = 'Clear'; row.appendChild(c); } else if (has && !(v && v.raw)) has.remove();
    }
    function set(id, v) { paint(id, v); o.onSet(id, v); }
    async function resolve(id, text) {
      var f = fields[id]; if (!f) return; var raw = String(text || '').trim();
      if (!raw) { set(id, null); return; }
      var q = { where: f.where, scope: o.scope() }, g = await R.get(f.source, raw, q);
      if (g.row) { set(id, valueOf(f, g.row)); return; }
      var fr = await R.find(f.source, raw, Object.assign({ limit: 2 }, q));
      if (fr.rows && fr.rows.length === 1) { set(id, valueOf(f, fr.rows[0])); return; }
      if (fr.rows && fr.rows.length > 1) { openPick(id, raw); return; }
      var problem = g.outside ? '"' + raw + '" is not one of the choices for this form.' : (g.error ? 'Cannot look up right now: ' + g.error : '"' + raw + '" was not found.');
      set(id, { raw: raw, key: null, problem: problem });
    }
    // ----- the pick list -----
    function closePick() { if (ov) { ov.remove(); ov = null; } }
    async function openPick(id, text) {
      var f = fields[id]; if (!f) return; closePick(); var page = 0, term = text || '';
      ov = document.createElement('div'); ov.style.cssText = 'position:fixed;inset:0;background:#0007;z-index:60;display:flex;align-items:center;justify-content:center;padding:10px';
      ov.innerHTML = '<div style="background:var(--card,#fff);color:var(--ink,#1c2733);border-radius:12px;padding:12px 14px;width:min(760px,100%);max-height:96vh;display:flex;flex-direction:column;gap:8px"><div class="row" style="display:flex;gap:8px;align-items:center"><b style="font-size:17px;flex:1" id="lkTitle"></b><button type="button" id="lkX">Close</button></div><input id="lkQ" data-pad="abc" inputmode="none" placeholder="Search" autocomplete="off" style="width:100%"><div id="lkList"></div><div class="row" style="display:flex;gap:8px;align-items:center"><button type="button" id="lkPrev">&lsaquo; Back</button><span class="small" id="lkPg" style="flex:1;text-align:center"></span><button type="button" id="lkNext">More &rsaquo;</button></div></div>';
      document.body.appendChild(ov);
      var $ = function (s) { return ov.querySelector(s); }; $('#lkTitle').textContent = (R.describe(f.source) || {}).label || f.source; $('#lkQ').value = term;
      var shown = [];
      async function draw() {
        var r = await R.find(f.source, term, { where: f.where, scope: o.scope(), limit: 500 }), rows = r.rows || [], pages = Math.max(1, Math.ceil(rows.length / PAGE)); if (page >= pages) page = pages - 1; shown = rows.slice(page * PAGE, page * PAGE + PAGE);
        var cols = (f.show && f.show.length ? f.show : ((R.describe(f.source) || {}).title || [])).slice(0, 4);
        $('#lkList').innerHTML = r.waiting ? '<div class="small" style="padding:12px">Fill in the fields above first; this list depends on them.</div>' : shown.length ? shown.map(function (x, i) {
          return '<button type="button" data-i="' + i + '" style="display:flex;width:100%;text-align:left;gap:14px;align-items:center;margin-bottom:4px;min-height:52px"><b style="min-width:90px">' + esc(titleOf(f, x) || x._key) + '</b>' + cols.map(function (c) { return '<span class="small">' + esc(labelOf(f, c)) + ' <b style="color:var(--ink,#1c2733)">' + esc(fmt(x[c])) + '</b></span>'; }).join('') + '</button>';
        }).join('') : '<div class="small" style="padding:12px">' + esc(r.error || 'Nothing matches.') + '</div>';
        $('#lkPg').textContent = rows.length + (rows.length === 1 ? ' record' : ' records') + (pages > 1 ? ' · page ' + (page + 1) + ' of ' + pages : '') + (r.error ? ' · ' + r.error : '');
        $('#lkPrev').disabled = page <= 0; $('#lkNext').disabled = page >= pages - 1;
      }
      $('#lkQ').addEventListener('input', function (e) { term = e.target.value; page = 0; draw(); });
      $('#lkPrev').onclick = function () { page--; draw(); }; $('#lkNext').onclick = function () { page++; draw(); }; $('#lkX').onclick = closePick;
      $('#lkList').addEventListener('click', function (e) { var b = e.target.closest('[data-i]'); if (!b) return; var row = shown[+b.dataset.i]; closePick(); if (row) set(id, valueOf(f, row)); });
      ov.addEventListener('click', function (e) { if (e.target === ov) closePick(); });
      await draw(); $('#lkQ').focus();
    }
    function bind(rootEl) {
      rootEl.addEventListener('keydown', function (e) { var t = e.target; if (t && t.dataset && t.dataset.lk && e.key === 'Enter') { e.preventDefault(); e.stopPropagation(); clearTimeout(timers[t.dataset.lk]); resolve(t.dataset.lk, t.value); } }, true);
      rootEl.addEventListener('change', function (e) { var t = e.target; if (t && t.dataset && t.dataset.lk) resolve(t.dataset.lk, t.value); });
      rootEl.addEventListener('input', function (e) { var t = e.target; if (t && t.dataset && t.dataset.lk) { var id = t.dataset.lk; clearTimeout(timers[id]); timers[id] = setTimeout(function () { var f = fields[id]; if (!f) return; var raw = t.value.trim(); if (!raw) { set(id, null); return; } R.get(f.source, raw, { where: f.where, scope: o.scope() }).then(function (g) { if (g.row && document.activeElement === t) set(id, valueOf(f, g.row)); }); }, 350); } });
      rootEl.addEventListener('click', function (e) {
        var p = e.target.closest && e.target.closest('[data-lkpick]'); if (p) { openPick(p.dataset.lkpick, ''); return; }
        var c = e.target.closest && e.target.closest('[data-lkclear]'); if (c) { var b = document.querySelector('[data-lk="' + c.dataset.lkclear.replace(/"/g, '\\"') + '"]'); if (b) b.value = ''; set(c.dataset.lkclear, null); }
      });
    }
    return { html: html, bind: bind, resolve: resolve, valueOf: valueOf, closePick: closePick };
  }
  var api = { create: create };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.FpLookupUI = api;
})(typeof window !== 'undefined' ? window : globalThis);
