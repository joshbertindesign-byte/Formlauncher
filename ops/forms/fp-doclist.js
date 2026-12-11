/* fp-doclist.js - the rules of "list" stages: a form screen that edits ONE shared document (people, shift settings, weight limits).
 * No screen, no network. A list stage says which document and which key inside it (doc, path), and how its rows are stored (shape):
 *   map    one row per key:  { "<key>": { ...other columns } }     (people; weight limits keep the key inside the value with storeKey)
 *          with scalar:"col" the value is just that column          (nominal weights: { "<part>": 0.123 })
 *   array  an ordered list of rows                                  (shifts)
 *   set    a list of ticked choices from `options`; all ticked = null (lines being tested: null means every line)
 *   Nothing else in the document is touched: apply() starts from the current document and replaces only `path`.
 * Columns are the stage's `fields`. Types: text, choice, number, time, pin (write-only: stored scrambled by the hook), longtext.
 */
(function (root) {
  'use strict';
  var norm = function (s) { return String(s || '').toLowerCase().replace(/[^a-z0-9]/g, ''); };
  var idOf = function (v) { return String(v == null ? '' : v).trim().replace(/^FP/, ''); };
  function clone(o) { return o == null ? o : JSON.parse(JSON.stringify(o)); }
  function keyOf(stage, row) { var v = row[stage.keyField]; return stage.keyNorm ? norm(v) : (stage.keyField === 'id' ? idOf(v) : String(v == null ? '' : v).trim()); }
  function nonKey(stage) { return (stage.fields || []).filter(function (f) { return f.name !== stage.keyField || stage.storeKey; }); }

  // rows for the screen, from the current document
  function rows(stage, doc, ctx) {
    var v = doc ? doc[stage.path] : undefined, out = [];
    if (stage.shape === 'set') { var all = (ctx && ctx.options && ctx.options[stage.id]) || stage.options || []; var on = Array.isArray(v) ? v : null; return all.map(function (o) { return { value: o, on: !on || on.indexOf(o) >= 0 }; }); }
    if (stage.shape === 'array') return (Array.isArray(v) ? v : []).map(function (r) { return clone(r); });
    Object.keys(v || {}).sort().forEach(function (k) {
      var val = v[k], r = {};
      if (stage.scalar) { r[stage.keyField] = k; r[stage.scalar] = val; if (stage.storeKey) r[stage.keyField] = val && val[stage.keyField] != null ? val[stage.keyField] : k; }
      else { r = clone(val) || {}; if (stage.storeKey && r[stage.keyField] != null) { /* key kept inside the value */ } else r[stage.keyField] = k; }
      out.push(r);
    });
    return out;
  }
  function blank(stage, f, v) { return v == null || String(v).trim() === ''; }
  // plain-language problems; [] = fine
  function check(stage, list, ctx) {
    var errs = [], seen = {}, fields = stage.fields || [];
    if (stage.shape === 'set') return errs;
    if (stage.minRows && list.length < stage.minRows) errs.push('Keep at least ' + stage.minRows + (stage.minRows === 1 ? ' row.' : ' rows.'));
    list.forEach(function (r, i) {
      var who = (stage.keyField && r[stage.keyField] ? '"' + r[stage.keyField] + '"' : 'Row ' + (i + 1)) + ': ';
      fields.forEach(function (f) {
        var v = r[f.name], hid = f.onlyWhen && !(f.onlyWhen.eq === undefined ? true : r[f.onlyWhen.field] === f.onlyWhen.eq);
        if (hid) return;
        if (f.type === 'pin') { if (!blank(stage, f, r.pinNew) && !/^\d{4,8}$/.test(String(r.pinNew).trim())) errs.push(who + 'the PIN must be 4 to 8 digits.'); return; }
        if (f.required && blank(stage, f, v)) { errs.push(who + (f.label || f.name) + ' is needed.'); return; }
        if (blank(stage, f, v)) return;
        if (f.type === 'number' && isNaN(+v)) errs.push(who + (f.label || f.name) + ' must be a number.');
        if (f.type === 'number' && f.min != null && +v < +f.min) errs.push(who + (f.label || f.name) + ' cannot be below ' + f.min + '.');
        if (f.type === 'number' && f.max != null && +v > +f.max) errs.push(who + (f.label || f.name) + ' cannot be above ' + f.max + '.');
        if (f.type === 'time' && !/^\d{2}:\d{2}$/.test(String(v))) errs.push(who + (f.label || f.name) + ' is not a time.');
        if (f.type === 'choice' && f.options && f.options.indexOf(v) < 0) errs.push(who + (f.label || f.name) + ' is not one of the choices.');
      });
      if (stage.pairMinMax && !blank(stage, null, r[stage.pairMinMax[0]]) && !blank(stage, null, r[stage.pairMinMax[1]]) && +r[stage.pairMinMax[0]] > +r[stage.pairMinMax[1]]) errs.push(who + 'the lowest value is above the highest.');
      if (stage.keyField) { var k = keyOf(stage, r); if (k && seen[k]) errs.push(who + 'appears twice.'); seen[k] = 1; }
    });
    return errs;
  }
  // the new document; hooks.hashPin(pin) -> Promise<{s,h}> (the adapter's pin hash), ctx.now = the site time string
  async function apply(stage, doc, list, ctx, hooks) {
    var d = clone(doc) || {}, v;
    if (stage.shape === 'set') { var on = list.filter(function (r) { return r.on; }).map(function (r) { return r.value; }); v = on.length === list.length ? null : on; }
    else if (stage.shape === 'array') v = list.map(function (r) { var o = {}; (stage.fields || []).forEach(function (f) { if (!blank(stage, f, r[f.name])) o[f.name] = r[f.name]; else if (f.type !== 'pin') o[f.name] = r[f.name] == null ? '' : r[f.name]; }); return o; });
    else {
      v = {};
      for (var i = 0; i < list.length; i++) {
        var r = list[i], k = keyOf(stage, r); if (!k) continue; var o;
        if (stage.scalar) { o = blank(stage, null, r[stage.scalar]) ? null : +r[stage.scalar]; if (o == null) continue; }
        else {
          o = {}; nonKey(stage).forEach(function (f) {
            if (f.type === 'pin') return; var x = r[f.name];
            if (f.onlyWhen && !(r[f.onlyWhen.field] === f.onlyWhen.eq)) return;
            o[f.name] = f.store === 'string' ? (x == null ? '' : String(x)) : (f.type === 'number' && !blank(stage, f, x) ? +x : (x == null ? '' : (typeof x === 'string' ? x.trim() : x)));
          });
          if (stage.keyField === 'id' && !stage.storeKey) { /* id is the key only */ }
          var pf = (stage.fields || []).filter(function (f) { return f.type === 'pin'; })[0];
          if (pf && (!pf.onlyWhen || r[pf.onlyWhen.field] === pf.onlyWhen.eq)) {
            if (!blank(stage, pf, r.pinNew)) o.pin = await hooks.hashPin(String(r.pinNew).trim()); else if (r.pin) o.pin = r.pin;
          }
        }
        v[k] = o;
      }
    }
    d[stage.path] = v; d.version = d.version || 1; if (ctx && ctx.now) d.saved = ctx.now; return d;
  }
  var api = { rows: rows, check: check, apply: apply, keyOf: keyOf, norm: norm, idOf: idOf };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.FpDocList = api;
})(typeof window !== 'undefined' ? window : globalThis);
