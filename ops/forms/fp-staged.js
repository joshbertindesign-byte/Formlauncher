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
  // a person or looked-up record stands for its id / key when a rule compares it
  function plain(v) { return v && typeof v === 'object' && !Array.isArray(v) ? (v.key != null ? v.key : v.id != null ? v.id : v.label) : v; }
  function holds(cond, scope) {   // { field, eq|ne|in|notIn|gt|gte|lt|lte|contains|blank|filled }  field is looked up in row (inside a repeat) else values; an array of conditions = all of them
    if (Array.isArray(cond)) return cond.every(function (c) { return holds(c, scope); });
    var raw = cond.field in (scope.row || {}) ? scope.row[cond.field] : (scope.values || {})[cond.field], v = plain(raw), many = Array.isArray(raw);
    var num = function (x) { return x !== '' && x != null && !isNaN(+x); };
    if ('eq' in cond) return many ? raw.indexOf(cond.eq) >= 0 : v === cond.eq;
    if ('ne' in cond) return many ? raw.indexOf(cond.ne) < 0 : v !== cond.ne;
    if ('in' in cond) return many ? raw.some(function (x) { return cond.in.indexOf(x) >= 0; }) : cond.in.indexOf(v) >= 0;
    if ('notIn' in cond) return many ? !raw.some(function (x) { return cond.notIn.indexOf(x) >= 0; }) : cond.notIn.indexOf(v) < 0;
    if ('gt' in cond) return num(v) && +v > +cond.gt;
    if ('gte' in cond) return num(v) && +v >= +cond.gte;
    if ('lt' in cond) return num(v) && +v < +cond.lt;
    if ('lte' in cond) return num(v) && +v <= +cond.lte;
    if ('contains' in cond) return String(many ? raw.join(',') : v == null ? '' : v).toLowerCase().indexOf(String(cond.contains).toLowerCase()) >= 0;
    if (cond.blank) return isBlank(v);
    if (cond.filled) return !isBlank(v);
    return true;
  }
  // ---- calculated fields: a formula over the screen's other number fields. + - * / ( ) and round() min() max() abs(). No eval. ----
  function tokens(src) { var t = [], re = /\s*(?:(\d+(?:\.\d+)?)|([a-z_][a-z0-9_]*)|([-+*\/(),]))/gy, m, last = 0; src = String(src || ''); while (last < src.length && (m = re.exec(src))) { last = re.lastIndex; t.push(m[1] != null ? { n: +m[1] } : m[2] ? { id: m[2] } : { op: m[3] }); } if (src.slice(last).trim()) throw new Error('bad'); return t; }
  var FNS = { round: function (a) { var d = a.length > 1 ? +a[1] : 0, k = Math.pow(10, d); return Math.round(a[0] * k) / k; }, min: function (a) { return Math.min.apply(null, a); }, max: function (a) { return Math.max.apply(null, a); }, abs: function (a) { return Math.abs(a[0]); } };
  function evalFormula(src, vals) {   // number, or null when an input is blank, not a number, or the formula divides by zero
    try {
      var t = tokens(src), i = 0, peek = function () { return t[i]; }, eat = function (o) { var x = t[i]; if (x && x.op === o) { i++; return true; } return false; };
      var NB = new Error('blank');
      function expr() { var a = term(); for (;;) { if (eat('+')) a += term(); else if (eat('-')) a -= term(); else return a; } }
      function term() { var a = unary(); for (;;) { if (eat('*')) a *= unary(); else if (eat('/')) { var b = unary(); if (b === 0) throw NB; a /= b; } else return a; } }
      function unary() { if (eat('-')) return -unary(); return prim(); }
      function prim() {
        var x = t[i++]; if (!x) throw new Error('end');
        if (x.n != null) return x.n; if (x.op === '(') { var v = expr(); if (!eat(')')) throw new Error('paren'); return v; }
        if (x.id) {
          if (peek() && peek().op === '(') { i++; var args = []; if (!eat(')')) { do { args.push(expr()); } while (eat(',')); if (!eat(')')) throw new Error('paren'); } if (!FNS[x.id]) throw new Error('fn'); return FNS[x.id](args); }
          var raw = vals[x.id]; if (raw === '' || raw == null || isNaN(+raw)) throw NB; return +raw;
        }
        throw new Error('syntax');
      }
      var r = expr(); if (i < t.length) throw new Error('extra'); return isFinite(r) ? r : null;
    } catch (e) { return null; }
  }
  function formulaFields(src) { try { return tokens(src).filter(function (x, i, a) { return x.id && !(a[i + 1] && a[i + 1].op === '(' ); }).map(function (x) { return x.id; }); } catch (e) { return null; } }
  function calcsOf(stage, values) {   // { name: number|null } for the stage's calculated fields (a later one may use an earlier one)
    var vals = Object.assign({}, values || {}), out = {};
    (stage.fields || []).forEach(function (f) { if (f.type !== 'calc') return; var r = evalFormula(f.formula, vals); if (r != null) { var d = f.decimals == null ? 3 : +f.decimals, k = Math.pow(10, d); r = Math.round(r * k) / k; } out[f.name] = r; vals[f.name] = r; });
    return out;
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
    if (f.count) { var n = +resolve(f.count, scope) || 1; var arr = Array.isArray(v) ? v : []; for (var i = 0; i < n; i++) checkOne(f, arr[i], where, errors, n > 1 ? ' ' + (i + 1) : '', scope); return; }
    checkOne(f, v, where, errors, '', scope);
  }
  function checkOne(f, v, where, errors, suffix, scope) {
    var label = (f.label || f.name) + suffix;
    if (f.type === 'person' && v && v.raw && !v.id && !f.free) { errors.push({ field: f.name, row: where, msg: 'ID ' + v.raw + ' was not found.' }); return; }
    if (f.type === 'lookup' && v && v.raw && v.key == null && !f.free) { errors.push({ field: f.name, row: where, msg: label + ': "' + v.raw + '" was not found.' }); return; }
    var needed = f.required || (f.requiredWhen && holds(f.requiredWhen, scope));
    if (f.type === 'calc') { if (v != null && v !== '') { if (f.grade) return; if (f.min != null && +v < f.min) errors.push({ field: f.name, row: where, msg: label + ' is ' + v + ', below ' + f.min + '.' }); if (f.max != null && +v > f.max) errors.push({ field: f.name, row: where, msg: label + ' is ' + v + ', above ' + f.max + '.' }); } else if (needed) errors.push({ field: f.name, row: where, msg: label + ' cannot be worked out yet.' }); return; }
    if (needed && isBlank(v && typeof v === 'object' && !Array.isArray(v) ? (v.id != null ? v.id : v.key != null ? v.key : (f.free ? v.raw : null)) : v)) { errors.push({ field: f.name, row: where, msg: label + ' is needed.' }); return; }
    if (isBlank(v)) return;
    if (f.type === 'number') {
      if (!NUM.test(String(v).trim())) { errors.push({ field: f.name, row: where, msg: label + ' must be a number.' }); return; }
      if (f.grade) return;   // a graded field records a value outside its limits as a Fail (gradeOf) instead of refusing it
      if (f.min != null && +v < f.min) errors.push({ field: f.name, row: where, msg: label + ' cannot be below ' + f.min + '.' });
      if (f.max != null && +v > f.max) errors.push({ field: f.name, row: where, msg: label + ' cannot be above ' + f.max + '.' });
    }
    if (f.type === 'multi' && Array.isArray(v) && f.options && v.some(function (x) { return f.options.indexOf(x) < 0; })) errors.push({ field: f.name, row: where, msg: label + ' has an answer that is not one of the choices.' });
    if ((f.type === 'text' || f.type === 'scan') && f.pattern) { var re = null; try { re = new RegExp('^(?:' + f.pattern + ')$'); } catch (e) { } if (re && !re.test(String(v).trim())) { errors.push({ field: f.name, row: where, msg: f.patternHint ? label + ': ' + f.patternHint : label + ' is not in the expected format.' }); return; } }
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
    var errors = [], scope = { values: Object.assign({}, input.values || {}, calcsOf(stage, input.values)), ctx: input.ctx || {} };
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
  function customOf(fields) { return (fields || []).filter(function (f) { return f.custom && f.type !== 'note' && f.type !== 'group'; }); }
  // one custom field's value into the entry's "x": numbers as numbers; a person as their name; a looked-up record as its KEY
  // (never a copy of the record), plus the few columns the author asked to keep (f.keep) as <name>_<column> so a report still reads after the data changes
  function putX(x, f, v) {
    if (f.type === 'lookup') {
      var key = v && typeof v === 'object' ? v.key : v; if (isBlank(key)) { if (v && v.raw && f.free) { x[f.name] = String(v.raw).trim(); return true; } return false; }
      x[f.name] = key; (f.keep || []).forEach(function (c) { var kv = v && v.keep ? v.keep[c] : undefined; if (!isBlank(kv)) x[f.name + '_' + c] = kv; }); return true;
    }
    var g = gradeOf(f, v); if (g) x[f.name + '_result'] = g;   // kept in the entry, so a later change of the limits does not rewrite history
    if (f.type === 'calc') { x[f.name] = +v; return true; }
    x[f.name] = f.type === 'number' && !isNaN(+v) ? +v : (v && typeof v === 'object' && !Array.isArray(v) ? (v.label || v.id || '') : v); return true;
  }
  // 'Pass' / 'Fail' for a number or calculated field marked grade with at least one limit; null when it is not graded or holds no number
  function gradeOf(f, v) {
    if (!f || !f.grade || (f.type !== 'number' && f.type !== 'calc') || (f.min == null && f.max == null)) return null;
    if (v == null || v === '' || !NUM.test(String(v).trim())) return null;
    return (f.min != null && +v < +f.min) || (f.max != null && +v > +f.max) ? 'Fail' : 'Pass';
  }
  function extrasFor(stage, input, rowVals, first) {   // { name: value } for the custom fields a form author added
    var x = {}, any = false;
    if (first) { var vals = Object.assign({}, input.values || {}, calcsOf(stage, input.values)), sc = { values: vals, ctx: input.ctx || {} };
      customOf(stage.fields).forEach(function (f) { if (!visible(f, sc)) return; var v = vals[f.name]; if (!isBlank(v) && putX(x, f, v)) any = true; }); }
    if (rowVals) customOf(stage.repeat && stage.repeat.fields).forEach(function (f) { var v = rowVals[f.name]; if (!isBlank(v) && putX(x, f, v)) any = true; });
    return any ? x : null;
  }
  // ---- one-screen / several-screen forms made in the editor (kind 'record'): one submission, optional table of rows ----
  // A form has several screens (def.stages); the answers share one list of names (unique across the form). One screen may carry a table of rows
  // (stage.rows = { title, minRows, maxRows, fields }): each row is the same questions again. A submission saves ONE ENTRY PER ROW (or one entry
  // when there is no table / no rows), each holding the screens' answers plus that row's, so a row that names a rack can be read back by rack.
  // A table can start with one row for each item of a look-up (stage.rows.prefill = that field's name: one row per line, say). Such a row counts
  // only once something else in it is filled in, so the lines nobody touched are neither checked nor saved.
  function liveRows(stage, rows) { var pre = stage.rows.prefill || ''; return (rows || []).filter(function (r) { return (stage.rows.fields || []).some(function (f) { return f.type !== 'note' && f.name !== pre && !isBlank(r && r[f.name]); }); }); }
  function rowStageOf(def) { return (def.stages || []).filter(function (s) { return s.rows; })[0] || null; }
  function valuesWithCalcs(def, values) { var v = Object.assign({}, values || {}); (def.stages || []).forEach(function (st) { Object.assign(v, calcsOf(st, v)); }); return v; }
  // a row's calculated fields: the formula may use the row's own numbers and the screens' answers
  function rowCalcs(rowsDef, vals, row) {
    var out = Object.assign({}, row), all = Object.assign({}, vals, out);
    (rowsDef.fields || []).forEach(function (f) { if (f.type !== 'calc') return; var r = evalFormula(f.formula, all); if (r != null) { var d = f.decimals == null ? 3 : +f.decimals, k = Math.pow(10, d); r = Math.round(r * k) / k; } out[f.name] = r; all[f.name] = r; });
    return out;
  }
  function checkRecord(def, input) {
    var errors = [], vals = valuesWithCalcs(def, input.values), ctx = input.ctx || {}, scope = { values: vals, ctx: ctx };
    (def.stages || []).forEach(function (st) {
      var add = function (errs) { errs.forEach(function (e) { e.stage = st.id; errors.push(e); }); };
      var errs = []; (st.fields || []).forEach(function (f) { checkField(f, scope, null, errs); }); add(errs);
      if (st.rows) {
        var rows = liveRows(st, input.rows).map(function (r) { return rowCalcs(st.rows, vals, r); }), min = +st.rows.minRows || 0, max = +st.rows.maxRows || 0, nm = st.rows.title || 'The table';
        if (rows.length < min) add([{ field: null, row: null, msg: nm + ' needs at least ' + min + (min === 1 ? ' row.' : ' rows.') }]);
        if (max && rows.length > max) add([{ field: null, row: null, msg: nm + ' can have at most ' + max + (max === 1 ? ' row.' : ' rows.') }]);
        rows.forEach(function (r, i) { var e2 = []; (st.rows.fields || []).forEach(function (f) { checkField(f, { values: vals, row: r, ctx: ctx }, i + 1, e2); }); add(e2); });
      }
    });
    return { errors: errors, ok: errors.length === 0 };
  }
  // A form with def.backdate lets the person say the record is for an EARLIER date and time (owner, 14 Dec 2026: QC enters records after the fact).
  // when = '' (now) or 'YYYY-MM-DDTHH:MM' from the box; now = local ISO time. The page saves at = that time and entered = the real time.
  function earlier(when, now) {
    if (isBlank(when)) return { ok: true, at: null };
    var m = /^(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2})(:\d{2})?$/.exec(String(when)); if (!m) return { ok: false, msg: 'Earlier date and time: fill in both the date and the time, or clear the box.' };
    var at = m[1] + 'T' + m[2] + (m[3] || ':00'); if (at > String(now)) return { ok: false, msg: 'Earlier date and time: it cannot be later than now.' };
    return { ok: true, at: at };
  }
  function buildRecord(def, input) {
    var ctx = input.ctx || {}, vals = valuesWithCalcs(def, input.values), st0 = def.stages[0], save = (st0.saves || [])[0], rs = rowStageOf(def), rows = rs ? liveRows(rs, input.rows).map(function (r) { return rowCalcs(rs.rows, vals, r); }) : [];
    function one(row, i) {
      var e = buildMap(save.map || {}, { values: vals, case: null, ctx: ctx, rowsByColl: {} }); e.t = save.t; if (!e.at) e.at = ctx.now;
      var x = {}, sc = { values: vals, ctx: ctx };
      (def.stages || []).forEach(function (st) { customOf(st.fields).forEach(function (f) { if (!visible(f, sc)) return; var v = vals[f.name]; if (!isBlank(v)) putX(x, f, v); }); });
      if (row) { (rs.rows.fields || []).forEach(function (f) { if (f.type === 'note' || !visible(f, { values: vals, row: row, ctx: ctx })) return; var v = row[f.name]; if (!isBlank(v)) putX(x, f, v); }); e.row = i + 1; e.rows = rows.length; }
      if (Object.keys(x).length) e.x = x; if (ctx.subId) e.sub = ctx.subId; return e;
    }
    return rows.length ? rows.map(one) : [one(null, 0)];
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

  var api = { gradeOf: gradeOf, rowCalcs: rowCalcs, valuesWithCalcs: valuesWithCalcs, checkRecord: checkRecord, buildRecord: buildRecord, earlier: earlier, liveRows: liveRows, calcsOf: calcsOf, evalFormula: evalFormula, formulaFields: formulaFields, openCase: openCase, stageAllowed: stageAllowed, check: check, build: build, resolve: resolve, holds: holds, isBlank: isBlank };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.FpStaged = api;
})(typeof window !== 'undefined' ? window : globalThis);
