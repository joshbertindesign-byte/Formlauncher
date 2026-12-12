/* fp-entries-view.js - the rules of the "All entries" view of a form made in the editor: newest first, a search box, a date range, and
 * "latest per <answer>" (the newest entry for each rack, each line ... , because entries are never changed, only added). No screen code.
 *   EV.select(entries, { q, from, to, latest })   the entries to show, newest first
 *   EV.summarize(entries, field)                  numbers over time (min / average / max, how many outside the limits), counts per answer, or entries per day
 *   EV.csv(entries, columns)                      the same list as CSV text (one line per entry; a table row is its own line)
 */
(function (root) {
  'use strict';
  var lc = function (v) { return String(v == null ? '' : v).toLowerCase(); };
  var blank = function (v) { return v == null || String(v).trim() === ''; };
  var txt = function (v) { return Array.isArray(v) ? v.join(', ') : v && typeof v === 'object' ? '' : v == null ? '' : String(v); };
  function select(entries, o) {
    o = o || {}; var words = lc(o.q).split(/\s+/).filter(Boolean);
    var list = (entries || []).map(function (e, i) { return [e, i]; }).sort(function (a, b) { var x = String(a[0].at || ''), y = String(b[0].at || ''); return x < y ? 1 : x > y ? -1 : b[1] - a[1]; }).map(function (p) { return p[0]; });
    list = list.filter(function (e) {
      var day = String(e.at || '').slice(0, 10); if (o.from && day < o.from) return false; if (o.to && day > o.to) return false;
      if (words.length) { var hay = lc([e.operatorName, e.operatorId, e.term].concat(Object.keys(e.x || {}).map(function (k) { return txt(e.x[k]); })).join(' ')); if (!words.every(function (w) { return hay.indexOf(w) >= 0; })) return false; }
      return true;
    });
    if (o.latest) { var seen = {}; list = list.filter(function (e) { var v = (e.x || {})[o.latest]; if (blank(v)) return false; var k = lc(txt(v)); if (seen[k]) return false; seen[k] = 1; return true; }); }
    return list;
  }
  function csv(entries, cols) {
    var q = function (v) { return '"' + String(v == null ? '' : v).replace(/"/g, '""') + '"'; };
    var head = ['When', 'By ID', 'By', 'Terminal', 'Row'].concat(cols.map(function (f) { return f.label || f.name; }));
    return [head.map(q).join(',')].concat((entries || []).map(function (e) { return [e.at, e.operatorId, e.operatorName, e.term, e.row || ''].concat(cols.map(function (f) { return txt((e.x || {})[f.name]); })).map(q).join(','); })).join('\r\n');
  }
  // field: a form field ({name, type, min, max, options}) or null for "entries per day"
  function summarize(entries, field) {
    var list = (entries || []).slice().sort(function (a, b) { return String(a.at || '') < String(b.at || '') ? -1 : String(a.at || '') > String(b.at || '') ? 1 : 0; });
    if (!field) { var days = {}; list.forEach(function (e) { var d = String(e.at || '').slice(0, 10); if (d) days[d] = (days[d] || 0) + 1; }); var keys = Object.keys(days).sort().slice(-14); return { kind: 'days', total: list.length, bars: keys.map(function (k) { return { label: k.slice(5), value: days[k] }; }) }; }
    if (field.type === 'number' || field.type === 'calc') {
      var pts = list.map(function (e) { var v = (e.x || {})[field.name]; return blank(v) || isNaN(+v) ? null : { at: e.at, v: +v }; }).filter(Boolean);
      if (!pts.length) return { kind: 'numbers', count: 0, points: [] };
      var vs = pts.map(function (p) { return p.v; }), sum = vs.reduce(function (a, b) { return a + b; }, 0), out = pts.filter(function (p) { return (field.min != null && p.v < +field.min) || (field.max != null && p.v > +field.max); }).length;
      return { kind: 'numbers', count: pts.length, points: pts, min: Math.min.apply(null, vs), max: Math.max.apply(null, vs), mean: sum / pts.length, last: pts[pts.length - 1].v, outside: out, lowLimit: field.min == null ? null : +field.min, highLimit: field.max == null ? null : +field.max };
    }
    var counts = {}, total = 0; list.forEach(function (e) { var v = (e.x || {})[field.name]; if (blank(v)) return; (Array.isArray(v) ? v : [v]).forEach(function (x) { var k = txt(x); if (k === '') return; counts[k] = (counts[k] || 0) + 1; total++; }); });
    var bars = Object.keys(counts).map(function (k) { return { label: k, value: counts[k] }; }).sort(function (a, b) { return b.value - a.value || (a.label < b.label ? -1 : 1); });
    if (bars.length > 10) { var rest = bars.slice(9).reduce(function (a, b) { return a + b.value; }, 0); bars = bars.slice(0, 9).concat([{ label: 'others', value: rest }]); }
    return { kind: 'counts', total: total, bars: bars };
  }
  var api = { select: select, csv: csv, summarize: summarize };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.FpEntriesView = api;
})(typeof window !== 'undefined' ? window : globalThis);
