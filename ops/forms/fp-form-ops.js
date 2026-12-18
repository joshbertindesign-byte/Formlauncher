/* fp-form-ops.js - what the form editor does to a definition, and the checks that run before Publish. No screen, no network.
 * Every operation returns a NEW definition (the editor keeps the old ones for Undo) or { error }.
 * Field locks: a field the platform's reports depend on has lock 'core' (only label and hint may change) or 'tunable' (label, hint, required, limits, unit).
 * A field the author adds has custom:true: it can be edited, moved and removed freely, and is saved inside the entry's "x" part, so no
 * reader and no database table has to change. */
(function (root) {
  'use strict';
  var ST = root.FpStaged || (typeof require !== 'undefined' ? require('./fp-staged.js') : null);
  var SRC = root.FpSources || (typeof require !== 'undefined' ? require('./fp-sources.js') : null);
  var FIELD_TYPES = [
    { type: 'text', label: 'Short text', hint: 'A name, a serial, a short answer' },
    { type: 'longtext', label: 'Long text', hint: 'A comment or note' },
    { type: 'number', label: 'Number', hint: 'A measurement or count, with limits' },
    { type: 'choice', label: 'Choice', hint: 'One answer from a list you type' },
    { type: 'yesno', label: 'Yes / No', hint: 'A check' },
    { type: 'passfail', label: 'Pass / Fail', hint: 'Two buttons: Pass and Fail', preset: true },
    { type: 'multi', label: 'Several choices', hint: 'Tick any number from a list you type' },
    { type: 'calc', label: 'Calculated', hint: 'Worked out from other number fields; nothing to type' },
    { type: 'date', label: 'Date', hint: 'A day' },
    { type: 'time', label: 'Time', hint: 'A time of day' },
    { type: 'person', label: 'Who (badge or ID)', hint: 'Scan or type an ID; the name shows' },
    { type: 'lookup', label: 'Look up existing data', hint: 'Pick a rack, part, person or earlier entry; only its key is saved' },
    { type: 'scan', label: 'Scan a code', hint: 'A barcode scanner types it in; the format can be checked' },
    { type: 'photo', label: 'Photo', hint: 'Take a picture (kept small; one entry per photo)' },
    { type: 'note', label: 'Fixed text', hint: 'An instruction shown on the form; nothing is saved' },
    { type: 'group', label: 'Box (group)', hint: 'A titled box on a laid-out screen: the fields below it sit inside, up to the next box; nothing is saved' }
  ];
  var KNOWN = FIELD_TYPES.filter(function (t) { return !t.preset; }).map(function (t) { return t.type; }).concat(['status', 'hour', 'pin']);
  var KEYS = { core: ['label', 'hint', 'w', 'big'], tunable: ['label', 'hint', 'w', 'big', 'required', 'min', 'max', 'step', 'unit'], custom: ['label', 'hint', 'w', 'big', 'required', 'min', 'max', 'grade', 'step', 'unit', 'options', 'type', 'text', 'name', 'source', 'where', 'show', 'keep', 'free', 'fill', 'formula', 'decimals', 'when', 'requiredWhen', 'pattern', 'patternHint', 'maxKB'] };
  function clone(o) { return JSON.parse(JSON.stringify(o)); }
  function groupOf(stage, g) { return g === 'repeat' ? (stage.repeat && stage.repeat.fields) : g === 'rows' ? (stage.rows && stage.rows.fields) : stage.fields; }
  // every field of a one-submission form (all screens, and the table's), so names stay unique and rules can look across screens
  function allFields(def) { var out = []; (def.stages || []).forEach(function (s) { (s.fields || []).forEach(function (f) { out.push(f); }); if (s.rows) (s.rows.fields || []).forEach(function (f) { out.push(f); }); if (s.repeat) (s.repeat.fields || []).forEach(function (f) { out.push(f); }); }); return out; }
  function headFields(def, st) { return def.kind === 'record' ? (def.stages || []).reduce(function (a, s) { return a.concat(s.fields || []); }, []) : (st.fields || []); }
  function locate(def, stageId, g, name) {
    var st = def.stages.filter(function (s) { return s.id === stageId; })[0]; if (!st) return { error: 'No such stage.' };
    var arr = groupOf(st, g); if (!arr) return { error: 'This stage has no such group of fields.' };
    var i = arr.map(function (f) { return f.name; }).indexOf(name); return { st: st, arr: arr, i: i, f: i >= 0 ? arr[i] : null };
  }
  function lockOf(f) { return f.custom ? 'custom' : (f.lock || 'core'); }
  function ensureArr(st, g) { if (g === 'repeat') { return st.repeat ? (st.repeat.fields = st.repeat.fields || []) : null; } if (g === 'rows') { return st.rows ? (st.rows.fields = st.rows.fields || []) : null; } return (st.fields = st.fields || []); }

  function addField(def, stageId, g, type) {
    var preset = type === 'passfail'; if (preset) type = 'choice';
    if (KNOWN.indexOf(type) < 0 || type === 'status' || type === 'hour' || type === 'pin') return { error: 'That kind of field cannot be added.' };
    var d = clone(def), st = d.stages.filter(function (s) { return s.id === stageId; })[0]; if (!st) return { error: 'No such stage.' };
    var arr = ensureArr(st, g); if (!arr) return { error: 'This stage has no repeating part.' };
    if (st.effect === 'close' && false) return { error: '' };
    var used = {}; allFields(d).forEach(function (f) { used[f.name] = 1; });
    var n = 1; while (used['x_' + type + '_' + n]) n++; var name = 'x_' + type + '_' + n, label = { text: 'New text', longtext: 'New notes', number: 'New number', choice: preset ? 'Result' : 'New choice', yesno: 'New yes/no', multi: 'New choices', calc: 'Calculated', date: 'New date', time: 'New time', person: 'Who', lookup: 'Rack', scan: 'Scanned code', photo: 'Photo', note: 'Note', group: 'New box' }[type];
    var f = { name: name, type: type, label: label, custom: true };
    if (type === 'choice') f.options = preset ? ['Pass', 'Fail'] : ['Option 1', 'Option 2'];
    if (type === 'multi') f.options = ['Option 1', 'Option 2', 'Option 3'];
    if (type === 'calc') { f.formula = ''; f.decimals = 2; }
    if (type === 'lookup') { f.source = 'racks'; f.show = ['number', 'colour', 'pieces']; f.hint = 'Scan or type the serial, or pick from the list'; }
    if (type === 'note') f.text = 'Type the instruction here.';
    arr.push(f); return { def: d, name: name };
  }
  function removeField(def, stageId, g, name) {
    var d = clone(def), L = locate(d, stageId, g, name); if (L.error) return L; if (!L.f) return { error: 'No such field.' };
    if (!L.f.custom) return { error: 'This field is used by the reports and cannot be removed. You can change its label and hint.' };
    L.arr.splice(L.i, 1); return { def: d };
  }
  function moveField(def, stageId, g, name, dir) {
    var d = clone(def), L = locate(d, stageId, g, name); if (L.error) return L; if (!L.f) return { error: 'No such field.' };
    var j = L.i + (dir < 0 ? -1 : 1); if (j < 0 || j >= L.arr.length) return { def: d }; var t = L.arr[L.i]; L.arr[L.i] = L.arr[j]; L.arr[j] = t; return { def: d };
  }
  function updateField(def, stageId, g, name, patch) {
    var d = clone(def), L = locate(d, stageId, g, name); if (L.error) return L; if (!L.f) return { error: 'No such field.' };
    var allowed = KEYS[lockOf(L.f)], bad = Object.keys(patch).filter(function (k) { return allowed.indexOf(k) < 0; });
    if (bad.length) return { error: 'This field is used by the reports: ' + bad.join(', ') + ' cannot be changed here.' };
    if ('name' in patch) {
      var nm = String(patch.name || '').trim();
      if (!/^[a-z][a-z0-9_]{0,39}$/.test(nm)) return { error: 'A field key is lower-case letters, numbers and underscores, starting with a letter.' };
      var taken = allFields(d).some(function (f) { return f !== L.f && f.name === nm; });
      if (taken) return { error: 'Another field already uses that key.' };
    }
    if ('w' in patch && patch.w !== '' && patch.w != null && !(patch.w >= 1 && patch.w <= 12 && patch.w === Math.floor(patch.w))) return { error: 'A width is 1 to 12 twelfths of the screen.' };
    if ('type' in patch && (KNOWN.indexOf(patch.type) < 0 || patch.type === 'status' || patch.type === 'hour' || patch.type === 'pin')) return { error: 'That kind of field is not available.' };
    Object.keys(patch).forEach(function (k) { var v = patch[k]; if (v === '' || v === null || v === undefined || v === false || (Array.isArray(v) && !v.length && k !== 'options')) delete L.f[k]; else L.f[k] = v; });
    if ('source' in patch && L.f.type === 'lookup') { delete L.f.where; delete L.f.keep; var ds = describeSource(d, L.f.source); L.f.show = ds ? (ds.title || []).slice() : []; }
    if ((L.f.type === 'choice' || L.f.type === 'multi') && !L.f.options) L.f.options = ['Option 1', 'Option 2'];
    return { def: d };
  }
  // ---- data sources a form may use: the built-in ones, plus any the form declares (the entries another form saved) ----
  function describeSource(def, name) { if (!SRC) return null; var c = SRC.catalogue(def && def.sources).filter(function (s) { return s.name === name; })[0]; if (!c) return null; var b = SRC.BUILTIN[name] || (def.sources || {})[name] || {}; return { name: name, label: c.label, key: c.key, fields: c.fields, title: b.title || c.key, search: b.search || c.key }; }
  function addSource(def, name, decl) {
    var d = clone(def); if (!/^[a-z][a-z0-9_]{0,29}$/.test(name || '')) return { error: 'A source name is lower-case letters, numbers and underscores.' };
    if (SRC && SRC.BUILTIN[name]) return { error: 'That name is used by a built-in source.' }; d.sources = d.sources || {}; if (d.sources[name]) return { error: 'There is already a source with that name.' };
    d.sources[name] = decl; return { def: d };
  }
  function removeSource(def, name) {
    var used = false; (def.stages || []).forEach(function (s) { (s.fields || []).concat(s.repeat && s.repeat.fields || []).forEach(function (f) { if (f.type === 'lookup' && f.source === name) used = true; }); });
    if (used) return { error: 'A field still looks up this source.' }; var d = clone(def); if (d.sources) { delete d.sources[name]; if (!Object.keys(d.sources).length) delete d.sources; } return { def: d };
  }
  function lintCalc(def, st, f, fw, err, pool) {
    var src = String(f.formula || '').trim(); if (!src) { err(fw, 'The calculation is empty.'); return; }
    var refs = ST && ST.formulaFields(src); if (!refs) { err(fw, 'The calculation cannot be read. Use numbers, field keys, + - * / ( ) and round, min, max, abs.'); return; }
    if (ST && ST.evalFormula(src, refs.reduce(function (o, k) { o[k] = 1.5; return o; }, {})) == null && !/\/\s*[a-z(]/.test(src)) err(fw, 'The calculation cannot be read.');
    refs.forEach(function (k) { var t = (pool || headFields(def, st)).filter(function (x) { return x.name === k; })[0]; if (!t) err(fw, 'The calculation uses "' + k + '", which is not a field on this screen.'); else if (t.name === f.name) err(fw, 'A calculation cannot use itself.'); else if (t.type !== 'number' && t.type !== 'calc') err(fw, 'The calculation uses "' + (t.label || k) + '", which is not a number.'); });
  }
  function lintRule(pool, f, what, conds, fw, err) {
    conds.forEach(function (c) {
      var t = c && pool.filter(function (x) { return x.name === c.field; })[0];
      if (!t) { err(fw, what + ' uses a field that is not on this screen.'); return; } if (t.name === f.name) { err(fw, what + ' cannot depend on the field itself.'); return; }
      if (['eq', 'ne', 'in', 'notIn', 'gt', 'gte', 'lt', 'lte', 'contains', 'blank', 'filled'].every(function (k) { return !(k in c); })) err(fw, what + ' has no test.');
      ['eq', 'ne', 'gt', 'gte', 'lt', 'lte', 'contains'].forEach(function (k) { if (k in c && String(c[k]).trim() === '') err(fw, what + ' "' + (t.label || t.name) + '" has no value.'); });
      ['in', 'notIn'].forEach(function (k) { if (k in c && !(c[k] || []).length) err(fw, what + ' "' + (t.label || t.name) + '" has no values.'); });
    });
  }
  function lintLookup(def, st, f, fw, err, warn, group) {
    var ds = describeSource(def, f.source); if (!ds) { err(fw, 'The data source "' + f.source + '" does not exist.'); return; }
    var has = function (n) { return ds.fields.some(function (x) { return x.name === n; }); }, here = headFields(def, st).map(function (x) { return x.name; });
    if (!ds.key.length) warn(fw, 'This source has no key, so only its fields can be shown, not a record chosen.');
    (f.where || []).forEach(function (c) {
      if (!c.f || !has(c.f)) { err(fw, 'A filter uses "' + c.f + '", which this source does not have.'); return; }
      if (SRC.OPS.indexOf(c.op || 'eq') < 0) err(fw, 'A filter uses an unknown test.');
      if (['empty', 'notempty', 'yes', 'no'].indexOf(c.op) < 0 && String(c.v == null ? '' : c.v).trim() === '') err(fw, 'The filter on "' + c.f + '" has no value.');
      if (typeof c.v === 'string' && c.v.charAt(0) === '$') { var ref = c.v.slice(1).split('.'); if (ref[0] !== 'values' || here.indexOf(ref[1]) < 0 || ref[1] === f.name) err(fw, 'The filter on "' + c.f + '" refers to a field that is not on this screen.'); }
    });
    (f.fill || []).forEach(function (m) { var tg = (group === 'rows' ? (st.rows.fields || []) : headFields(def, st)).filter(function (x) { return x.name === m.to; })[0]; if (!has(m.from)) err(fw, 'Pre-fill takes "' + m.from + '", which the source does not have.'); if (!tg || tg.name === f.name || !tg.custom || ['note', 'calc', 'lookup', 'person'].indexOf(tg.type) >= 0) err(fw, 'Pre-fill cannot write into "' + m.to + '".'); });
    (f.show || []).concat(f.keep || []).forEach(function (n) { if (!has(n)) err(fw, 'The column "' + n + '" is not in the source.'); });
  }
  // ---- screens and the table of rows (forms made in the editor, kind 'record') ----
  function addStage(def, title) {
    if (def.kind !== 'record') return { error: 'Screens can only be added to a form you made.' }; var d = clone(def), n = 1; while (d.stages.some(function (s) { return s.id === 's' + n; })) n++;
    d.stages.push({ id: 's' + n, title: String(title || '').trim() || 'Screen ' + (d.stages.length + 1), needs: 'any', effect: 'keep', custom: true, fields: [] }); return { def: d, id: 's' + n };
  }
  function removeStage(def, stageId) {
    var d = clone(def), i = d.stages.map(function (s) { return s.id; }).indexOf(stageId); if (i < 0) return { error: 'No such screen.' }; if (!d.stages[i].custom) return { error: 'The first screen cannot be removed.' };
    d.stages.splice(i, 1); return { def: d };
  }
  function moveStage(def, stageId, dir) {
    var d = clone(def), i = d.stages.map(function (s) { return s.id; }).indexOf(stageId), j = i + (dir < 0 ? -1 : 1); if (i < 1) return { error: 'The first screen stays first.' }; if (j < 1 || j >= d.stages.length) return { def: d };
    var t = d.stages[i]; d.stages[i] = d.stages[j]; d.stages[j] = t; return { def: d };
  }
  function addTable(def, stageId) {
    if (def.kind !== 'record') return { error: 'A table can only be added to a form you made.' }; if ((def.stages || []).some(function (s) { return s.rows; })) return { error: 'A form can have one table of rows.' };
    var d = clone(def), st = d.stages.filter(function (s) { return s.id === stageId; })[0]; if (!st) return { error: 'No such screen.' }; st.rows = { title: 'Rows', addLabel: 'Add a row', minRows: 1, fields: [] }; return { def: d };
  }
  function removeTable(def, stageId) { var d = clone(def), st = d.stages.filter(function (s) { return s.id === stageId; })[0]; if (!st || !st.rows) return { error: 'This screen has no table.' }; delete st.rows; return { def: d }; }
  function updateTable(def, stageId, patch) {
    var d = clone(def), st = d.stages.filter(function (s) { return s.id === stageId; })[0]; if (!st || !st.rows) return { error: 'This screen has no table.' };
    ['title', 'addLabel'].forEach(function (k) { if (k in patch) { if (String(patch[k]).trim() === '') delete st.rows[k]; else st.rows[k] = patch[k]; } });
    ['minRows', 'maxRows'].forEach(function (k) { if (k in patch) { var v = patch[k]; if (v === '' || v == null) delete st.rows[k]; else if (isNaN(+v) || +v < 0 || +v !== Math.floor(+v)) return; else st.rows[k] = +v; } });
    // prefill: the name of a look-up question in the table; the table then starts with one row for each item of that look-up
    if ('prefill' in patch) { var pf = String(patch.prefill || ''); if (!pf) delete st.rows.prefill; else if ((st.rows.fields || []).some(function (f) { return f.name === pf && f.type === 'lookup'; })) st.rows.prefill = pf; else return { error: 'Pick a look-up question of this table.' }; }
    return { def: d };
  }
  function updateStage(def, stageId, patch) {
    var d = clone(def), st = d.stages.filter(function (s) { return s.id === stageId; })[0]; if (!st) return { error: 'No such stage.' };
    if ('layout' in patch) { if (patch.layout) st.layout = true; else delete st.layout; }
    ['title', 'saveLabel'].forEach(function (k) { if (k in patch) { if (patch[k] === '' && k === 'title') return; if (patch[k] === '') delete st[k]; else st[k] = patch[k]; } }); return { def: d };
  }
  var SHOW_ON = ['line', 'planner', 'hub'];
  function updateForm(def, patch) {
    var d = clone(def); if ('title' in patch && patch.title) d.title = patch.title;
    if ('showOn' in patch) { var v = patch.showOn || []; if (!Array.isArray(v) || v.some(function (x) { return SHOW_ON.indexOf(x) < 0; })) return { error: 'Show on: line, planner or hub.' }; if (v.length && v.length < SHOW_ON.length) d.showOn = SHOW_ON.filter(function (x) { return v.indexOf(x) >= 0; }); else delete d.showOn; }
    if ('backdate' in patch) { if (patch.backdate) d.backdate = true; else delete d.backdate; }
    if ('leaseMinutes' in patch) {   // how long a badge-in holds this form with no touch (fp-lease.js); empty = the usual 3 minutes
      var lm = patch.leaseMinutes; if (lm === '' || lm == null) delete d.leaseMinutes; else if (!/^\d+$/.test(String(lm).trim()) || +lm < 1 || +lm > 60) return { error: 'Badge-in: 1 to 60 minutes, or leave it empty for 3.' }; else d.leaseMinutes = +lm; }
    return { def: d };
  }

  // ---- a new form from the starting template: ONE screen, saved as one entry per submission in the stream 'form:<id>' ----
  function slug(t) { return String(t || '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 40); }
  function newRecordForm(id, title) {
    return { fp: 'staged', v: 1, id: id, kind: 'record', title: title, stream: 'form:' + id, stages: [{
      id: 'main', title: title, needs: 'any', effect: 'keep', saveLabel: 'Save',
      fields: [
        { name: 'who', type: 'person', label: 'Your ID', required: true, lock: 'tunable', hint: 'Scan your badge or type your ID' },
        { name: 'notes', type: 'longtext', label: 'Notes', custom: true }],
      saves: [{ t: id, primary: true, map: { operatorId: 'values.who.id', operatorName: 'values.who.name' } }] }] };
  }
  // ---- checks before Publish ----
  function lint(def, base) {
    var out = [], err = function (where, msg) { out.push({ level: 'error', where: where, msg: msg }); }, warn = function (where, msg) { out.push({ level: 'warn', where: where, msg: msg }); };
    if (!def || def.fp !== 'staged' || def.v !== 1) { err('Form', 'This is not a staged form definition (version 1).'); return out; }
    if (!def.id || !/^[a-z0-9][a-z0-9-]*$/.test(def.id)) err('Form', 'The form needs an id of lower-case letters, numbers and dashes.');
    if (!String(def.title || '').trim()) err('Form', 'The form needs a title.');
    if (!def.stream) err('Form', 'The form needs a data stream.');
    if (def.kind === 'record') { if (!(def.stages || []).length) err('Form', 'The form needs at least one screen.'); if ((def.stages || []).filter(function (s) { return s.rows; }).length > 1) err('Form', 'A form can have one table of rows.'); var seen = {}; allFields(def).forEach(function (f) { if (f.name && seen[f.name]) err('Form', 'The key "' + f.name + '" is used twice: keys must be unique across all screens.'); seen[f.name] = 1; }); (def.stages || []).slice(1).forEach(function (s) { if ((s.saves || []).length) err('Form', 'Only the first screen saves.'); }); }
    Object.keys(def.sources || {}).forEach(function (n) { var s = def.sources[n], sw = 'Data source "' + n + '"'; if (s.type === 'entries' && !s.stream) err(sw, 'The source needs a stream.'); if (SRC && SRC.BUILTIN[n]) err(sw, 'This name is used by a built-in source.'); });
    var ids = {}; (def.stages || []).forEach(function (st) {
      if (st.kind === 'list') { if (!st.doc || !st.path) err('Stage "' + (st.title || st.id) + '"', 'A list screen needs a document and a place in it.'); }
      var w = 'Stage "' + (st.title || st.id) + '"';
      if (!st.id || ids[st.id]) err(w, 'Stage ids must be unique.'); ids[st.id] = 1;
      if (!String(st.title || '').trim()) err(w, 'The stage needs a title.');
      if (st.saveLabel === undefined && ((st.saves || []).length || st.kind === 'list') && st.id !== 'claim') warn(w, 'No label for the Save button.');
      var names = {}, all = (st.fields || []).map(function (f) { return ['fields', f]; }).concat((st.repeat && st.repeat.fields || []).map(function (f) { return ['repeat', f]; })).concat((st.rows && st.rows.fields || []).map(function (f) { return ['rows', f]; }));
      all.forEach(function (p) {
        var f = p[1], fw = w + ', field "' + (f.label || f.name) + '"';
        if (!f.name || names[f.name]) err(fw, 'Field names must be unique within a stage.'); names[f.name] = 1;
        if (KNOWN.indexOf(f.type) < 0) err(fw, 'Unknown kind of field: ' + f.type + '.');
        if (f.type !== 'note' && f.type !== 'group' && !String(f.label || '').trim()) err(fw, 'The field needs a label.');
        if (f.type === 'note' && !String(f.text || '').trim()) err(fw, 'The fixed text is empty.');
        if (f.type === 'group' && p[0] !== 'fields') err(fw, 'A box can only sit among the fields of a screen, not in a table.');
        if (p[0] === 'rows' && !f.custom) err(fw, 'Table fields must be your own fields.');
        if (f.type === 'lookup') lintLookup(def, st, f, fw, err, warn, p[0]);
        if (f.type === 'multi') { var mo = f.options || []; if (mo.length < 2) err(fw, 'A list of choices needs at least two options.'); if (mo.some(function (x) { return !String(x).trim(); })) err(fw, 'An option is empty.'); if (new Set(mo).size !== mo.length) err(fw, 'Two options are the same.'); }
        if ((f.type === 'text' || f.type === 'scan') && f.pattern) { try { new RegExp('^(?:' + f.pattern + ')$'); } catch (e) { err(fw, 'The format is not a valid pattern.'); } }
        if (f.type === 'photo') { if (def.kind !== 'record') err(fw, 'Photos are only available in forms made in the editor.'); if (f.maxKB != null && !(+f.maxKB >= 10 && +f.maxKB <= 150)) err(fw, 'The photo size limit is 10 to 150 KB.'); }
        if (f.type === 'calc') { if (p[0] === 'repeat') err(fw, 'A calculated field cannot be in a repeating part.'); else lintCalc(def, st, f, fw, err, p[0] === 'rows' ? (st.rows.fields || []).concat(headFields(def, st)) : headFields(def, st)); }
        [['when', 'Show only when'], ['requiredWhen', 'Required when']].forEach(function (rk) { var c = f[rk[0]]; if (c) lintRule(p[0] === 'repeat' ? (st.repeat && st.repeat.fields || []) : p[0] === 'rows' ? (st.rows.fields || []).concat(headFields(def, st)) : headFields(def, st), f, rk[1], [].concat(c), fw, err); });
        if (f.type === 'number' && f.min != null && f.max != null && +f.min > +f.max) err(fw, 'The lowest value is above the highest.');
        if (f.type === 'number' && f.min != null && isNaN(+f.min)) err(fw, 'The lowest value must be a number.');
        if (f.type === 'number' && f.max != null && isNaN(+f.max)) err(fw, 'The highest value must be a number.');
        if (f.type === 'choice' && !f.optionsFrom) { var o = f.options || []; if (o.length < 2) err(fw, 'A choice needs at least two options.'); if (o.some(function (x) { return !String(x).trim(); })) err(fw, 'An option is empty.'); if (new Set(o).size !== o.length) err(fw, 'Two options are the same.'); }
      });
      if (st.saves) st.saves.forEach(function (s) { JSON.stringify(s.map || {}, function (k, v) { if (typeof v === 'string' && v.indexOf('values.') === 0) { var n = v.split('.')[1]; if (!(st.fields || []).some(function (f) { return f.name === n; }) && !(def.case && n === 'x')) err(w, 'A save uses the field "' + n + '" which is not on this stage.'); } return v; }); });
    });
    if (base) (base.stages || []).forEach(function (bs) {
      var st = (def.stages || []).filter(function (s) { return s.id === bs.id; })[0]; if (!st) { err('Stage "' + bs.title + '"', 'This stage is used by the reports and cannot be removed.'); return; }
      [['fields', bs.fields], ['repeat', bs.repeat && bs.repeat.fields]].forEach(function (p) { (p[1] || []).forEach(function (bf) {
        var f = (groupOf(st, p[0]) || []).filter(function (x) { return x.name === bf.name; })[0], w = 'Stage "' + (st.title || st.id) + '", field "' + (bf.label || bf.name) + '"';
        if (!f) { err(w, 'This field is used by the reports and cannot be removed.'); return; }
        if (f.type !== bf.type) err(w, 'The kind of this field cannot be changed.');
        if (bf.lock === 'core' && !!f.required !== !!bf.required) err(w, 'This field must stay ' + (bf.required ? 'required' : 'optional') + '.');
      }); });
    });
    return out;
  }
  var api = { slug: slug, newRecordForm: newRecordForm, FIELD_TYPES: FIELD_TYPES, addField: addField, removeField: removeField, moveField: moveField, updateField: updateField, updateStage: updateStage, addStage: addStage, removeStage: removeStage, moveStage: moveStage, addTable: addTable, removeTable: removeTable, updateTable: updateTable, allFields: allFields, headFields: headFields, updateForm: updateForm, SHOW_ON: SHOW_ON, addSource: addSource, removeSource: removeSource, describeSource: describeSource, lint: lint, lockOf: lockOf, clone: clone };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.FpFormOps = api;
})(typeof window !== 'undefined' ? window : globalThis);
