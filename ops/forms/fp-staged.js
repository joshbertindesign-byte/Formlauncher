/* fp-staged.js - the engine of staged forms (see docs/roadmap/staged-forms.md). NO screen code, NO network, NO storage:
 * it only answers questions about a form definition and a list of entries, so it is tested on its own (fp-staged.test.js).
 *   openCase(def, entries, keyValue)      -> the opening entry of the open case for that key (e.g. the line), or null
 *   stageAllowed(def, stage, open)        -> '' when the stage may be used now, else a plain-language reason
 *   check(def, stage, input, helpers)     -> { errors:[{field,row,msg}], signoff:[reason...], ok }   (ok = may Save)
 *   build(def, stage, input, helpers)     -> the entries a Save would write, in order (same shapes the old pages wrote)
 * input = { values:{}, rows:{ <collection>: { <rowId>: {...} } }, ctx:{ now, term, caseId, person, collections:{}, ... }, case: <opening entry> }
 * helpers = named, reviewed functions a definition may call (never code inside the definition itself).
 */
(function (root) {
  'use strict';
  var NUM = /^-?\d+(\.\d+)?$/;
  function isBlank(v) { return v == null || v === '' || (Array.isArray(v) && v.every(isBlank)); }
  function ms(s) { return new Date(s).getTime(); }

  // ---- paths: values.x  row.x  item.x  case.x  ctx.x  const:text  and "{path}" templates ----
  function get(obj, parts) { var o = obj; for (var i = 0; i < parts.length; i++) { if (o == null) return undefined; o = o[parts[i]]; } return o; }
  function resolve(p, scope) {
    if (typeof p !== 'string') return p;
    if (p.indexOf('const:') === 0) return p.slice(6);
    if (p.indexOf('{') >= 0) return p.replace(/\{([^}]+)\}/g, function (_, q) { var v = resolve(q, scope); return v == null ? '' : v; });
    var parts = p.split('.'), head = parts.shift();
    if (head === 'row') { var r = scope.row || {}; return parts[0] in r ? get(r, parts) : get(scope.item || {}, parts); }
    if (head === 'item' || head === 'values' || head === 'case' || head === 'ctx') return get(scope[head], parts);
    return undefined;
  }
  function holds(cond, scope) {   // { field, eq|ne|in|notIn|gt|blank|filled }  field is looked up in row (inside a repeat) else values
    var v = cond.field in (scope.row || {}) ? scope.row[cond.field] : (scope.values || {})[cond.field];
    if ('eq' in cond) return v === cond.eq;
    if ('ne' in cond) return v !== cond.ne;
    if ('in' in cond) return cond.in.indexOf(v) >= 0;
    if ('notIn' in cond) return cond.notIn.indexOf(v) < 0;
    if ('gt' in cond) return +v > cond.gt;
    if (cond.blank) return isBlank(v);
    if (cond.filled) return !isBlank(v);
    return true;
  }
  function visible(field, scope) { return !field.when || holds(field.when, scope); }

  // ---- the case: the last opening entry with no closing entry ----
  function openCase(def, entries, keyValue) {
    var c = def.case, closed = {};
    entries.forEach(function (e) { if (e.t === c.closeType) closed[e[c.idField]] = true; });
    var opens = entries.filter(function (e) { return e.t === c.openType && e[c.key] === keyValue && !closed[e[c.idField]]; }).sort(function (a, b) { return ms(a.at) - ms(b.at); });
    return opens.length ? opens[opens.length - 1] : null;
  }
  function stageAllowed(def, stage, open) {
    if (stage.needs === 'open' && !open) return 'Nothing is open yet: start first.';
    if (stage.needs === 'closed' && open) return 'Already open: finish it first.';
    return '';
  }

  // ---- checking a stage ----
  function rowsOf(stage, input) {   // [{ id, item, row }] for the repeat of a stage
    if (!stage.repeat) return [];
    var coll = (input.ctx.collections || {})[stage.repeat.over] || [], vals = (input.rows || {})[stage.repeat.over] || {};
    return coll.map(function (it) { var id = it[stage.repeat.id || 'letter']; return { id: id, item: it, row: vals[id] || {} }; });
  }
  function checkField(f, scope, where, errors) {
    if (!visible(f, scope)) return;
    var v = scope.row && f.name in scope.row ? scope.row[f.name] : (scope.values || {})[f.name];
    if (f.count) { var n = +resolve(f.count, scope) || 1; var arr = Array.isArray(v) ? v : []; for (var i = 0; i < n; i++) checkOne(f, arr[i], where, errors, n > 1 ? ' ' + (i + 1) : ''); return; }
    checkOne(f, v, where, errors, '');
  }
  function checkOne(f, v, where, errors, suffix) {
    var label = (f.label || f.name) + suffix;
    if (f.type === 'person' && v && v.raw && !v.id && !f.free) { errors.push({ field: f.name, row: where, msg: 'ID ' + v.raw + ' was not found.' }); return; }
    if (f.type === 'lookup' && v && v.raw && v.key == null && !f.free) { errors.push({ field: f.name, row: where, msg: label + ': "' + v.raw + '" was not found.' }); return; }
    if (f.required && isBlank(v && typeof v === 'object' && !Array.isArray(v) ? (v.id != null ? v.id : v.key) : v)) { errors.push({ field: f.name, row: where, msg: label + ' is needed.' }); return; }
    if (isBlank(v)) return;
    if (f.type === 'number') {
      if (!NUM.test(String(v).trim())) { errors.push({ field: f.name, row: where, msg: label + ' must be a number.' }); return; }
      if (f.min != null && +v < f.min) errors.push({ field: f.name, row: where, msg: label + ' cannot be below ' + f.min + '.' });
      if (f.max != null && +v > f.max) errors.push({ field: f.name, row: where, msg: label + ' cannot be above ' + f.max + '.' });
    }
    if (f.type === 'choice' && f.options && f.options.indexOf(v) < 0) errors.push({ field: f.name, row: where, msg: label + ' is not one of the choices.' });
    if (f.type === 'person' && f.role && v && v.role !== f.role) errors.push({ field: f.name, row: where, msg: (v.name || v.raw) + ' is not a ' + f.role + '.' });
  }
  function signoffReasons(stage, input, helpers, plain) {
    var out = [], rules = stage.signoffWhen || [];
    function scan(scope, where) {
      rules.forEach(function (r) {
        if (r.helper) { var fn = helpers && helpers[r.helper]; if (fn) (fn(scope, input.ctx) || []).forEach(function (m) { out.push((where ? where + ': ' : '') + m); }); }
        else if (holds(r.if, scope) && visible({ when: r.when }, scope)) out.push((where ? where + ': ' : '') + r.text);
      });
    }
    if (stage.repeat) rowsOf(stage, input).forEach(function (r) { scan({ values: input.values, row: r.row, item: r.item, ctx: input.ctx }, plain ? '' : r.id); });
    else scan({ values: input.values, ctx: input.ctx }, '');
    return out;
  }
  function check(def, stage, input, helpers) {
    var errors = [], scope = { values: input.values || {}, ctx: input.ctx || {} };
    (stage.fields || []).forEach(function (f) { checkField(f, scope, null, errors); });
    if (stage.repeat) {
      var rs = rowsOf(stage, input);
      if (!rs.length) errors.push({ field: null, row: null, msg: stage.repeat.emptyText || 'Nothing to record here.' });
      rs.forEach(function (r) { (stage.repeat.fields || []).forEach(function (f) { checkField(f, { values: input.values || {}, row: r.row, item: r.item, ctx: input.ctx || {} }, r.id, errors); }); });
    }
    (stage.require || []).forEach(function (q) { var c = (input.ctx.collections || {})[q.collection]; if (!c || !c.length) errors.push({ field: null, row: null, msg: q.text }); });
    var signoff = signoffReasons(stage, input, helpers);
    if (signoff.length && !input.ctx.signoff) errors.push({ field: 'signoff', row: null, msg: 'A supervisor must sign off: ' + signoff.join('; ') });
    return { errors: errors, signoff: signoff, ok: errors.length === 0 };
  }

  // ---- building the entries a Save writes ----
  function buildMap(map, scope) {
    var o = {};
    Object.keys(map).forEach(function (k) {
      var spec = map[k];
      if (spec && typeof spec === 'object' && spec.collect) {
        var coll = (scope.ctx.collections || {})[spec.collect] || [];
        o[k] = coll.map(function (it) { return buildMap(spec.map, { values: scope.values, row: (scope.rowsByColl[spec.collect] || {})[it[spec.id || 'letter']] || {}, item: it, case: scope.case, ctx: scope.ctx, rowsByColl: scope.rowsByColl }); });
      } else if (spec && typeof spec === 'object' && 'ifSignoff' in spec) {
        o[k] = scope.ctx.signoff && scope.discrepancy && scope.discrepancy.length ? resolve(spec.ifSignoff, scope) : null;
      } else o[k] = resolve(spec, scope);
    });
    return o;
  }
  function blankHidden(stage, scope) {   // fields hidden by a rule are saved blank, arrays of blanks keep their length
    var row = {}; (stage.repeat && stage.repeat.fields || []).forEach(function (f) {
      var v = scope.row[f.name];
      if (!visible(f, scope)) { row[f.name] = f.count ? Array(+resolve(f.count, scope) || 1).fill('') : ''; }
      else if (f.store === 'number') row[f.name] = +v || 0;   // counts are saved as numbers (as the old page did); readings stay as typed
      else row[f.name] = f.count ? (Array.isArray(v) ? v.slice() : Array(+resolve(f.count, scope) || 1).fill('')) : (v == null ? '' : v);
    }); return row;
  }
  function customOf(fields) { return (fields || []).filter(function (f) { return f.custom && f.type !== 'note'; }); }
  // one custom field's value into the entry's "x": numbers as numbers; a person as their name; a looked-up record as its KEY
  // (never a copy of the record), plus the few columns the author asked to keep (f.keep) as <name>_<column> so a report still reads after the data changes
  function putX(x, f, v) {
    if (f.type === 'lookup') {
      var key = v && typeof v === 'object' ? v.key : v; if (isBlank(key)) { if (v && v.raw && f.free) { x[f.name] = String(v.raw).trim(); return true; } return false; }
      x[f.name] = key; (f.keep || []).forEach(function (c) { var kv = v && v.keep ? v.keep[c] : undefined; if (!isBlank(kv)) x[f.name + '_' + c] = kv; }); return true;
    }
    x[f.name] = f.type === 'number' && !isNaN(+v) ? +v : (v && typeof v === 'object' && !Array.isArray(v) ? (v.label || v.id || '') : v); return true;
  }
  function extrasFor(stage, input, rowVals, first) {   // { name: value } for the custom fields a form author added
    var x = {}, any = false;
    if (first) customOf(stage.fields).forEach(function (f) { var v = (input.values || {})[f.name]; if (!isBlank(v) && putX(x, f, v)) any = true; });
    if (rowVals) customOf(stage.repeat && stage.repeat.fields).forEach(function (f) { var v = rowVals[f.name]; if (!isBlank(v) && putX(x, f, v)) any = true; });
    return any ? x : null;
  }
  function build(def, stage, input, helpers) {
    var ctx = input.ctx, out = [], rowsByColl = {};
    if (stage.repeat) { var rs = rowsOf(stage, input); rowsByColl[stage.repeat.over] = {}; rs.forEach(function (r) { rowsByColl[stage.repeat.over][r.id] = blankHidden(stage, { values: input.values, row: r.row, item: r.item, ctx: ctx }); }); }
    (stage.saves || []).forEach(function (s) {
      var base = { values: input.values || {}, case: input.case, ctx: ctx, rowsByColl: rowsByColl };
      function emit(scope) {
        if (s.onlyIf && !holds(s.onlyIf, scope)) return;
        var e = buildMap(s.map, scope); e.t = s.t; if (!e.at) e.at = ctx.now;
        if (s.primary) { var xs = extrasFor(stage, input, null, true); if (xs) e.x = xs; }
        out.push(e);
      }
      if (s.per) {
        var coll = (ctx.collections || {})[s.per] || [];
        coll.forEach(function (it) {
          var row = (rowsByColl[s.per] || {})[it[s.id || 'letter']] || {}, sc = Object.assign({}, base, { row: row, item: it });
          sc.discrepancy = signoffReasons({ signoffWhen: stage.signoffWhen, repeat: stage.repeat }, { values: input.values, rows: { [s.per]: { [it[s.id || 'letter']]: row } }, ctx: Object.assign({}, ctx, { collections: Object.assign({}, ctx.collections, { [s.per]: [it] }) }) }, helpers, true);
          if (s.onlyIf && !holds(s.onlyIf, sc)) return;
          var e = buildMap(s.map, sc); e.t = s.t; if (!e.at) e.at = ctx.now; if (s.withDiscrepancy) e.discrepancy = sc.discrepancy;
          if (s.primary) { var xr = extrasFor(stage, input, row, coll.indexOf(it) === 0); if (xr) e.x = xr; }
          out.push(e);
        });
      } else emit(Object.assign({}, base, { row: {}, item: null }));
    });
    return out;
  }

  var api = { openCase: openCase, stageAllowed: stageAllowed, check: check, build: build, resolve: resolve, holds: holds, isBlank: isBlank };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.FpStaged = api;
})(typeof window !== 'undefined' ? window : globalThis);
