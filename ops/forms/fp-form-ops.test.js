// node ops/forms/fp-form-ops.test.js
const assert = require('assert'), O = require('./fp-form-ops.js'), S = require('./fp-staged.js'), base = require('./shift-sheet.form.json');
let n = 0; const t = (name, fn) => { try { fn(); n++; console.log('ok   ' + name); } catch (e) { console.log('FAIL ' + name + '\n     ' + e.stack.split('\n').slice(0, 3).join('\n     ')); process.exitCode = 1; } };
const errs = d => O.lint(d, base).filter(x => x.level === 'error');
t('the shipped definition passes the checks', () => assert.deepStrictEqual(errs(base), [], JSON.stringify(errs(base))));
t('core fields: only label and hint change', () => {
  const ok = O.updateField(base, 'start', 'fields', 'badge', { label: 'Badge number', hint: 'Scan it' }); assert.strictEqual(ok.def.stages[0].fields.find(f => f.name === 'badge').label, 'Badge number');
  assert.ok(O.updateField(base, 'start', 'fields', 'badge', { required: false }).error); assert.ok(O.updateField(base, 'start', 'fields', 'badge', { type: 'text' }).error);
});
t('tunable fields: required and limits may change', () => {
  const r = O.updateField(base, 'hourly', 'repeat', 'length', { required: true, min: 100, max: 200, unit: 'in' }); assert.ok(!r.error); const f = r.def.stages[1].repeat.fields.find(f => f.name === 'length'); assert.deepStrictEqual([f.required, f.min, f.max, f.unit], [true, 100, 200, 'in']);
  const back = O.updateField(r.def, 'hourly', 'repeat', 'length', { required: false }); assert.ok(!('required' in back.def.stages[1].repeat.fields.find(f => f.name === 'length')));
});
t('core and tunable fields cannot be removed', () => { assert.ok(O.removeField(base, 'start', 'fields', 'badge').error); assert.ok(O.removeField(base, 'hourly', 'repeat', 'speed').error); });
t('adding a field: unique name, custom, passes the checks; the original is untouched', () => {
  const a = O.addField(base, 'end', 'fields', 'text'), b = O.addField(a.def, 'end', 'fields', 'text'); assert.notStrictEqual(a.name, b.name); assert.strictEqual(base.stages[4].fields.length, 3);
  assert.deepStrictEqual(errs(b.def), []);
});
t('a repeat field can only be added where a stage repeats', () => { assert.ok(O.addField(base, 'start', 'repeat', 'text').error); assert.ok(!O.addField(base, 'hourly', 'repeat', 'text').error); });
t('custom fields can be edited, moved, removed', () => {
  let a = O.addField(base, 'end', 'fields', 'choice'), d = a.def; d = O.updateField(d, 'end', 'fields', a.name, { label: 'Reason', options: ['Done', 'Waiting'], required: true }).def; d = O.moveField(d, 'end', 'fields', a.name, -1).def;
  assert.strictEqual(d.stages[4].fields[2].name, a.name); assert.deepStrictEqual(d.stages[4].fields[2].options, ['Done', 'Waiting']); d = O.removeField(d, 'end', 'fields', a.name).def; assert.strictEqual(d.stages[4].fields.length, 3);
});
t('moving a core field only changes the order', () => { const m = O.moveField(base, 'start', 'fields', 'cal', -1).def; assert.deepStrictEqual(m.stages[0].fields.map(f => f.name), ['crew', 'pri', 'cal', 'badge']); assert.deepStrictEqual(errs(m), []); });
t('checks: empty label, bad limits, one-option choice, duplicate options', () => {
  let a = O.addField(base, 'end', 'fields', 'number'), d = O.updateField(a.def, 'end', 'fields', a.name, { label: ' ', min: 5, max: 1 }).def;
  const msg = errs(d).map(x => x.msg).join('|'); assert.ok(/needs a label/.test(msg) && /lowest value is above/.test(msg));
  let c = O.addField(base, 'end', 'fields', 'choice'); c = O.updateField(c.def, 'end', 'fields', c.name, { options: ['A'] }).def; assert.ok(errs(c).some(x => /at least two/.test(x.msg)));
  c = O.updateField(c, 'end', 'fields', 'x_choice_1', { options: ['A', 'A'] }).def; assert.ok(errs(c).some(x => /Two options/.test(x.msg)));
});
t('checks: a removed or retyped core field, or one made optional, is refused', () => {
  const d = O.clone(base); d.stages[0].fields = d.stages[0].fields.filter(f => f.name !== 'badge'); assert.ok(errs(d).some(x => /cannot be removed/.test(x.msg)));
  const e = O.clone(base); e.stages[0].fields[2].required = false; assert.ok(errs(e).some(x => /must stay required/.test(x.msg)));
  const g = O.clone(base); g.stages = g.stages.filter(s => s.id !== 'end'); assert.ok(errs(g).some(x => /stage is used by the reports/.test(x.msg)));
});
t('stage and form text', () => { const d = O.updateStage(O.updateForm(base, { title: 'Line shift sheet' }).def, 'end', { title: 'Close the shift', saveLabel: 'Finish' }).def; assert.strictEqual(d.title, 'Line shift sheet'); assert.strictEqual(d.stages[4].saveLabel, 'Finish'); assert.strictEqual(O.updateStage(base, 'end', { title: '' }).def.stages[4].title, 'End shift'); });
t('custom fields are saved inside "x" of the main entry and nowhere else', () => {
  let a = O.addField(base, 'end', 'fields', 'text'), d = O.updateField(a.def, 'end', 'fields', a.name, { label: 'Remarks' }).def;
  const dies = [{ letter: 'A', key: 'k', number: 'V1', length: '1', colour: 'W' }], st = d.stages[4], input = { values: { cale: 'Yes', [a.name]: 'all good' }, rows: { dies: { A: { pieces: '3' } } }, ctx: { now: '2026-12-11T10:00:00', term: 'T', key: 'L', collections: { dies }, made: [] }, case: { shiftId: 's' } };
  assert.ok(S.check(d, st, input, {}).ok); const out = S.build(d, st, input, {});
  assert.deepStrictEqual(out.map(e => e.x || null), [null, { [a.name]: 'all good' }]); assert.strictEqual(out[1].t, 'shift-end');
});
t('a custom number per die is saved inside "x" of each hourly entry', () => {
  let a = O.addField(base, 'hourly', 'repeat', 'number'), d = O.updateField(a.def, 'hourly', 'repeat', a.name, { label: 'Barrel temp', min: 100, max: 300, unit: 'C' }).def;
  const dies = [{ letter: 'A', cuts: 1 }, { letter: 'B', cuts: 1 }], st = d.stages[1], rows = { A: { status: 'Running', [a.name]: '250' }, B: { status: 'Idle / down', [a.name]: '120' } };
  const input = { values: { hour: 1 }, rows: { dies: rows }, ctx: { now: 'n', term: 'T', key: 'L', runId: 'r', collections: { dies } }, case: { shiftId: 's' } };
  assert.ok(S.check(d, st, input, { weightIssues: () => [] }).ok); const out = S.build(d, st, input, { weightIssues: () => [] });
  assert.deepStrictEqual(out.map(e => e.x || null), [{ [a.name]: 250 }, { [a.name]: 120 }]);
  rows.A[a.name] = '900'; assert.ok(S.check(d, st, input, { weightIssues: () => [] }).errors.some(e => /above 300/.test(e.msg)));
});
t('a new form from the template passes the checks and saves one entry with its own fields in x', () => {
  const d = O.newRecordForm('pre-start-check', 'Pre-start check'); assert.deepStrictEqual(O.lint(d, null), []); assert.strictEqual(O.slug('Pre-start Check!'), 'pre-start-check');
  const a = O.addField(d, 'main', 'fields', 'number'), r = O.updateField(a.def, 'main', 'fields', a.name, { name: 'temp_c', label: 'Temp', min: 0, max: 100 }); assert.ok(!r.error);
  const st = r.def.stages[0], input = { values: { who: { raw: '1', id: '1', name: 'Ann' }, temp_c: '55', notes: 'ok' }, rows: {}, ctx: { now: 'n', term: 'T', key: '', collections: {} }, case: null };
  assert.ok(S.check(r.def, st, input, {}).ok); assert.deepStrictEqual(S.build(r.def, st, input, {}), [{ operatorId: '1', operatorName: 'Ann', t: 'pre-start-check', at: 'n', x: { notes: 'ok', temp_c: 55 } }]);
  input.values.temp_c = '500'; assert.ok(!S.check(r.def, st, input, {}).ok);
});
t('a field key: lower case, unique; only custom fields can be renamed', () => {
  const d = O.newRecordForm('f', 'F'), a = O.addField(d, 'main', 'fields', 'text');
  assert.ok(O.updateField(a.def, 'main', 'fields', a.name, { name: 'Bad Key' }).error); assert.ok(O.updateField(a.def, 'main', 'fields', a.name, { name: 'notes' }).error); assert.ok(O.updateField(d, 'main', 'fields', 'who', { name: 'x' }).error);
  assert.ok(!O.updateField(a.def, 'main', 'fields', a.name, { name: 'serial' }).error);
});
t('the shipped People and Settings forms pass the checks', () => { ['people', 'site-settings'].forEach(id => assert.deepStrictEqual(O.lint(require('./' + id + '.form.json'), require('./' + id + '.form.json')).filter(x => x.level === 'error'), [])); });
const errs2 = d => O.lint(d).filter(x => x.level === 'error');
t('lookup field: add, point at a source, filters, lint', () => {
  let d = O.newRecordForm('rk', 'Rack check'), r = O.addField(d, 'main', 'fields', 'lookup'); assert.ok(!r.error); d = r.def; const nm = r.name, f = () => d.stages[0].fields.find(x => x.name === nm);
  assert.strictEqual(f().source, 'racks'); assert.deepStrictEqual(errs2(d), []);
  d = O.updateField(d, 'main', 'fields', nm, { where: [{ f: 'line', op: 'eq', v: '$values.who' }, { f: 'counted', op: 'no' }] }).def; assert.deepStrictEqual(errs2(d), []);
  assert.ok(errs2(O.updateField(d, 'main', 'fields', nm, { where: [{ f: 'nope', op: 'eq', v: 'x' }] }).def).length);
  assert.ok(errs2(O.updateField(d, 'main', 'fields', nm, { where: [{ f: 'line', op: 'eq', v: '' }] }).def).length);
  assert.ok(errs2(O.updateField(d, 'main', 'fields', nm, { where: [{ f: 'line', op: 'eq', v: '$values.ghost' }] }).def).length);
  assert.ok(errs2(O.updateField(d, 'main', 'fields', nm, { source: 'ghost' }).def).length);
  const sw = O.updateField(d, 'main', 'fields', nm, { source: 'people' }).def; assert.deepStrictEqual(f.call(null) && sw.stages[0].fields.find(x => x.name === nm).show, ['id', 'name']); assert.strictEqual(sw.stages[0].fields.find(x => x.name === nm).where, undefined);
  assert.ok(errs2(O.updateField(d, 'main', 'fields', nm, { show: ['colour', 'zzz'] }).def).length);
});
t('declared sources: add, name rules, cannot remove while used', () => {
  let d = O.newRecordForm('rk', 'Rack check'); const decl = { type: 'entries', stream: 'form:qc', key: ['serial'], fields: [{ name: 'serial', label: 'Serial', type: 'text' }, { name: 'result', label: 'Result', type: 'text' }] };
  assert.ok(O.addSource(d, 'racks', decl).error); assert.ok(O.addSource(d, 'Bad Name', decl).error); d = O.addSource(d, 'qc', decl).def; assert.ok(O.addSource(d, 'qc', decl).error);
  let r = O.addField(d, 'main', 'fields', 'lookup'); d = O.updateField(r.def, 'main', 'fields', r.name, { source: 'qc' }).def; assert.deepStrictEqual(errs2(d), []); assert.ok(O.removeSource(d, 'qc').error);
  d = O.removeField(d, 'main', 'fields', r.name).def; d = O.removeSource(d, 'qc').def; assert.strictEqual(d.sources, undefined);
});
t('new field kinds: pass/fail preset, several choices, calculated; checks on rules, calculations, pre-fill', () => {
  let d = O.newRecordForm('nk', 'New kinds'); const add = ty => { const r = O.addField(d, 'main', 'fields', ty); d = r.def; return r.name; };
  const pf = add('passfail'), mu = add('multi'), n1 = add('number'), n2 = add('number'), cc = add('calc'), tx = add('text');
  const f = nm => d.stages[0].fields.find(x => x.name === nm), up = (nm, p) => { const r = O.updateField(d, 'main', 'fields', nm, p); assert.ok(!r.error, r.error); d = r.def; };
  assert.strictEqual(f(pf).type, 'choice'); assert.deepStrictEqual(f(pf).options, ['Pass', 'Fail']); assert.strictEqual(f(mu).type, 'multi'); assert.strictEqual(f(cc).type, 'calc');
  assert.ok(errs2(d).some(e => /calculation is empty/.test(e.msg)));
  up(cc, { formula: n1 + ' * ' + n2 }); assert.deepStrictEqual(errs2(d), []);
  up(cc, { formula: n1 + ' + ghost' }); assert.ok(errs2(d).some(e => /ghost/.test(e.msg))); up(cc, { formula: n1 + ' + ' + tx }); assert.ok(errs2(d).some(e => /not a number/.test(e.msg))); up(cc, { formula: cc + ' + 1' }); assert.ok(errs2(d).some(e => /itself/.test(e.msg))); up(cc, { formula: n1 + ' +' }); assert.ok(errs2(d).some(e => /cannot be read/.test(e.msg))); up(cc, { formula: n1 + ' / ' + n2 }); assert.deepStrictEqual(errs2(d), []);
  up(tx, { when: [{ field: pf, eq: 'Fail' }], requiredWhen: { field: pf, eq: 'Fail' } }); assert.deepStrictEqual(errs2(d), []);
  up(tx, { when: [{ field: 'ghost', eq: 'x' }] }); assert.ok(errs2(d).some(e => /not on this screen/.test(e.msg))); up(tx, { when: [{ field: tx, eq: 'x' }] }); assert.ok(errs2(d).some(e => /itself/.test(e.msg))); up(tx, { when: [{ field: pf, eq: '' }] }); assert.ok(errs2(d).some(e => /no value/.test(e.msg))); up(tx, { when: [{ field: pf, in: [] }] }); assert.ok(errs2(d).some(e => /no values/.test(e.msg))); up(tx, { when: null }); assert.strictEqual(f(tx).when, undefined);
  up(mu, { options: ['A'] }); assert.ok(errs2(d).some(e => /at least two/.test(e.msg))); up(mu, { options: ['A', 'B'] });
  const lk = add('lookup'); up(lk, { fill: [{ from: 'colour', to: tx }] }); assert.deepStrictEqual(errs2(d), []);
  up(lk, { fill: [{ from: 'nope', to: tx }] }); assert.ok(errs2(d).some(e => /Pre-fill takes/.test(e.msg))); up(lk, { fill: [{ from: 'colour', to: 'who' }] }); assert.ok(errs2(d).some(e => /cannot write into/.test(e.msg))); up(lk, { fill: [{ from: 'colour', to: lk }] }); assert.ok(errs2(d).some(e => /cannot write into/.test(e.msg)));
});
t('screens and a table of rows: add, move, remove, unique keys across screens, lint', () => {
  let d = O.newRecordForm('ms', 'Multi'); const r1 = O.addStage(d, 'Readings'); d = r1.def; assert.strictEqual(r1.id, 's1'); assert.ok(d.stages[1].custom); assert.deepStrictEqual(errs2(d), []);
  const r2 = O.addStage(d, 'Sign-off'); d = r2.def; assert.deepStrictEqual(d.stages.map(s => s.id), ['main', 's1', 's2']);
  d = O.moveStage(d, 's2', -1).def; assert.deepStrictEqual(d.stages.map(s => s.id), ['main', 's2', 's1']); assert.ok(O.moveStage(d, 'main', 1).error); assert.deepStrictEqual(O.moveStage(d, 's2', -1).def.stages.map(s => s.id), ['main', 's2', 's1']);
  assert.ok(O.removeStage(d, 'main').error); d = O.removeStage(d, 's2').def; assert.deepStrictEqual(d.stages.map(s => s.id), ['main', 's1']);
  assert.ok(O.addTable(d, 'nope').error); d = O.addTable(d, 's1').def; assert.ok(O.addTable(d, 'main').error); assert.strictEqual(d.stages[1].rows.minRows, 1);
  let r = O.addField(d, 's1', 'rows', 'lookup'); d = r.def; r = O.addField(d, 's1', 'rows', 'number'); d = r.def; const nm = r.name; assert.ok(errs2(O.addField(d, 's1', 'rows', 'calc').def).some(e => /calculation is empty/.test(e.msg)));
  // names are unique across screens and the table
  const dup = O.addField(d, 'main', 'fields', 'text'); assert.ok(!errs2(dup.def).some(e => /used twice/.test(e.msg))); const dd = JSON.parse(JSON.stringify(dup.def)); dd.stages[1].fields = [{ name: nm, type: 'text', label: 'Dup', custom: true }]; assert.ok(errs2(dd).some(e => /used twice/.test(e.msg)));
  // a rule in the table may look at a header answer or a sibling; a calculation may use any screen's numbers
  const ok = O.updateField(d, 's1', 'rows', nm, { when: [{ field: 'notes', filled: true }] }); assert.ok(!ok.error); assert.ok(!errs2(ok.def).some(e => /not on this screen/.test(e.msg)));
  const tb = O.updateTable(d, 's1', { title: 'Racks checked', minRows: '2', maxRows: 5, addLabel: 'Add rack' }).def.stages[1].rows; assert.strictEqual(tb.title, 'Racks checked'); assert.strictEqual(tb.minRows, 2); assert.strictEqual(tb.maxRows, 5); assert.strictEqual(O.updateTable(d, 's1', { minRows: -1 }).def.stages[1].rows.minRows, 1);
  d = O.removeTable(d, 's1').def; assert.strictEqual(d.stages[1].rows, undefined);
  assert.ok(O.addStage(base, 'x').error);
});
t('show on: only line / planner / hub; all or none = everyone', () => {
  let d = O.newRecordForm('so', 'Show'); d = O.updateForm(d, { showOn: ['hub', 'line'] }).def; assert.deepStrictEqual(d.showOn, ['line', 'hub']); assert.ok(O.updateForm(d, { showOn: ['bad'] }).error);
  assert.strictEqual(O.updateForm(d, { showOn: ['line', 'planner', 'hub'] }).def.showOn, undefined); assert.strictEqual(O.updateForm(d, { showOn: [] }).def.showOn, undefined); assert.deepStrictEqual(O.updateForm(d, { title: 'X' }).def.showOn, ['line', 'hub']);
});
t('table: calculations may use the row and the screens; pre-fill targets are the same row', () => {
  let d = O.newRecordForm('tc', 'Table calc'); d = O.addStage(d, 'Rows').def; d = O.addTable(d, 's1').def; const mk = (g, ty, p) => { const r = O.addField(d, 's1', g, ty); d = O.updateField(r.def, 's1', g, r.name, p).def; return r.name; };
  const hw = (() => { const r = O.addField(d, 'main', 'fields', 'number'); d = O.updateField(r.def, 'main', 'fields', r.name, { name: 'target', label: 'Target' }).def; return 'target'; })();
  const w = mk('rows', 'number', { name: 'w', label: 'Weight' }), l = mk('rows', 'number', { name: 'l', label: 'Length' }), c = mk('rows', 'calc', { name: 'wpf', label: 'lb/ft', formula: 'w / l - target', decimals: 3 });
  assert.deepStrictEqual(errs2(d), []); d = O.updateField(d, 's1', 'rows', 'wpf', { formula: 'w / ghost' }).def; assert.ok(errs2(d).some(e => /ghost/.test(e.msg))); d = O.updateField(d, 's1', 'rows', 'wpf', { formula: 'w / l' }).def;
  const lk = mk('rows', 'lookup', { name: 'rk', label: 'Rack' }), tx = mk('rows', 'text', { name: 'col', label: 'Colour' });
  d = O.updateField(d, 's1', 'rows', 'rk', { fill: [{ from: 'colour', to: 'col' }] }).def; assert.deepStrictEqual(errs2(d), []);
  d = O.updateField(d, 's1', 'rows', 'rk', { fill: [{ from: 'colour', to: 'target' }] }).def; assert.ok(errs2(d).some(e => /cannot write into/.test(e.msg)));
});
t('scan and photo fields: format pattern, photo limits, photos only in forms made in the editor', () => {
  let d = O.newRecordForm('sp', 'Scan'); let r = O.addField(d, 'main', 'fields', 'scan'); d = r.def; const sc = r.name; r = O.addField(d, 'main', 'fields', 'photo'); d = r.def; const ph = r.name;
  assert.deepStrictEqual(errs2(d), []); d = O.updateField(d, 'main', 'fields', sc, { pattern: '[0-9]{6}', patternHint: 'Six digits' }).def; assert.deepStrictEqual(errs2(d), []);
  assert.ok(errs2(O.updateField(d, 'main', 'fields', sc, { pattern: '([0-9' }).def).some(e => /valid pattern/.test(e.msg)));
  assert.ok(errs2(O.updateField(d, 'main', 'fields', ph, { maxKB: 500 }).def).some(e => /10 to 150/.test(e.msg))); assert.deepStrictEqual(errs2(O.updateField(d, 'main', 'fields', ph, { maxKB: 60 }).def), []);
  const bad = JSON.parse(JSON.stringify(d)); bad.kind = 'staged'; assert.ok(errs2(bad).some(e => /only available in forms made in the editor/.test(e.msg)));
});
t('a table can be set to start with a row for each item of one of its look-ups', () => {
  let d = { fp: 'staged', v: 1, id: 't', kind: 'record', stream: 'form:t', stages: [{ id: 'main', fields: [], rows: { fields: [{ name: 'line', type: 'lookup', source: 'lines' }, { name: 'n', type: 'number' }] } }] };
  assert.ok(O.updateTable(d, 'main', { prefill: 'n' }).error, 'not a look-up'); assert.ok(O.updateTable(d, 'main', { prefill: 'nope' }).error);
  d = O.updateTable(d, 'main', { prefill: 'line' }).def; assert.strictEqual(d.stages[0].rows.prefill, 'line');
  d = O.updateTable(d, 'main', { prefill: '' }).def; assert.ok(!('prefill' in d.stages[0].rows));
});
t('updateForm: earlier date and time can be allowed and taken away again', () => {
  const d0 = O.newRecordForm('bd', 'Back date'), a = O.updateForm(d0, { backdate: true }).def; assert.strictEqual(a.backdate, true);
  assert.ok(!('backdate' in O.updateForm(a, { backdate: false }).def)); assert.ok(!('backdate' in O.updateForm(d0, { title: 'X' }).def));
  assert.strictEqual(O.updateForm(d0, { leaseMinutes: '10' }).def.leaseMinutes, 10); assert.ok(!('leaseMinutes' in O.updateForm(O.updateForm(d0, { leaseMinutes: 10 }).def, { leaseMinutes: '' }).def)); assert.ok(O.updateForm(d0, { leaseMinutes: 0 }).error); assert.ok(O.updateForm(d0, { leaseMinutes: 'x' }).error);
});
console.log(n + ' passed');
