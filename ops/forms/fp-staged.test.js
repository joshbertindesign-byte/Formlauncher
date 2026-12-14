// node ops/forms/fp-staged.test.js   (no browser, no network)
const assert = require('assert'), S = require('./fp-staged.js'), def = require('./shift-sheet.form.json');
let n = 0; const t = (name, fn) => { try { fn(); n++; console.log('ok   ' + name); } catch (e) { console.log('FAIL ' + name + '\n     ' + e.message); process.exitCode = 1; } };
const stage = id => def.stages.find(s => s.id === id);
const dies = [{ letter: 'A', key: 'k1', number: 'V816', length: '12 ft', colour: 'White', cuts: 1 }, { letter: 'B', key: 'k2', number: 'V819', length: '12 ft', colour: 'White', cuts: 2 }];
const ctx = (extra) => Object.assign({ now: '2026-12-11T08:00:00', term: 'T1', key: 'Line 3', caseId: 'T1-abc', runId: 'T1-abc-1', collections: { dies }, signoff: null }, extra || {});
// the helper the real page will provide: weights outside limits
const helpers = { weightIssues: (scope) => { const out = []; if (scope.row.status !== 'Running') return out; (scope.row.weights || []).forEach((w, i) => { if (w !== '' && +w > 0.033) out.push('weight ' + (i + 1) + ' over 0.033'); }); return out; } };

t('definition has the five stages', () => assert.deepStrictEqual(def.stages.map(s => s.id), ['start', 'hourly', 'claim', 'changeover', 'end']));
t('openCase: last open start on that line, ignoring closed shifts', () => {
  const E = [{ t: 'shift-start', shiftId: 's1', line: 'Line 3', at: '2026-12-10T06:00:00' }, { t: 'shift-end', shiftId: 's1', line: 'Line 3', at: '2026-12-10T18:00:00' },
    { t: 'shift-start', shiftId: 's2', line: 'Line 3', at: '2026-12-11T06:00:00' }, { t: 'shift-start', shiftId: 's3', line: 'Line 1', at: '2026-12-11T06:00:00' }];
  assert.strictEqual(S.openCase(def, E, 'Line 3').shiftId, 's2'); assert.strictEqual(S.openCase(def, E, 'Line 2'), null);
});
t('stageAllowed: start only when closed, others only when open', () => {
  assert.strictEqual(S.stageAllowed(def, stage('start'), null), ''); assert.ok(S.stageAllowed(def, stage('start'), {}));
  assert.ok(S.stageAllowed(def, stage('hourly'), null)); assert.strictEqual(S.stageAllowed(def, stage('hourly'), {}), '');
});
t('start: needs crew, order, badge, caliper', () => {
  const r = S.check(def, stage('start'), { values: {}, ctx: ctx() }, helpers); assert.strictEqual(r.ok, false); assert.strictEqual(r.errors.length, 4);
  const r2 = S.check(def, stage('start'), { values: { crew: 'Day', pri: 1, badge: { raw: '1001', id: '1001', name: 'Ann', role: 'operator' }, cal: 'Yes' }, ctx: ctx() }, helpers); assert.strictEqual(r2.ok, true);
});
t('start: no dies means it cannot start', () => {
  const r = S.check(def, stage('start'), { values: { crew: 'Day', pri: 1, badge: { id: '1', name: 'A' }, cal: 'Yes' }, ctx: ctx({ collections: { dies: [] } }) }, helpers); assert.ok(r.errors.some(e => /No needs/.test(e.msg)));
});
t('start: writes the old shift-start shape and one partial per orphaned carry', () => {
  const c = ctx({ trainee: false, pri: 2, carryFrom: 'prev', carry: [{ key: 'k1', die: 'A', pieces: 40, use: 'adopt' }, { key: 'x', die: '', pieces: 5, use: 'orphan' }], diesWithNominal: dies.map(d => Object.assign({ nom: 0.03 }, d)),
    collections: { dies, orphans: [{ key: 'x', number: 'V900', length: '10 ft', colour: 'Black', pieces: 5, why: 'the order changed' }] } });
  const out = S.build(def, stage('start'), { values: { crew: 'Day', pri: 2, badge: { id: '1001', name: 'Ann' }, cal: 'Yes' }, ctx: c }, helpers);
  assert.deepStrictEqual(out.map(e => e.t), ['partial', 'shift-start']);
  assert.strictEqual(out[0].id, 'T1-abc-p-x'); assert.strictEqual(out[0].shiftId, 'T1-abc');
  assert.deepStrictEqual(out[1], { t: 'shift-start', shiftId: 'T1-abc', runId: 'T1-abc-1', line: 'Line 3', crew: 'Day', operatorId: '1001', operatorName: 'Ann', trainee: false, caliperOn: 'Yes', pri: 2, dies: c.diesWithNominal, carryFrom: 'prev', carry: c.carry, at: '2026-12-11T08:00:00' });
});
const open = { t: 'shift-start', shiftId: 'T1-abc', line: 'Line 3', operatorId: '1001', operatorName: 'Ann' };
const hourlyRows = { A: { status: 'Running', color: 'OK', gauge: 'OK', length: '144', speed: '1.2', weights: ['0.03'] }, B: { status: 'Running', color: 'OK', gauge: 'Fail', length: '144', speed: '1.2', weights: ['0.03', '0.05'] } };
t('hourly: a failed check or out-of-range weight needs a supervisor, and says why', () => {
  const r = S.check(def, stage('hourly'), { values: { hour: 2 }, rows: { dies: hourlyRows }, ctx: ctx(), case: open }, helpers);
  assert.strictEqual(r.ok, false); assert.deepStrictEqual(r.signoff, ['B: gauge check failed', 'B: weight 2 over 0.033']);
  const r2 = S.check(def, stage('hourly'), { values: { hour: 2 }, rows: { dies: hourlyRows }, ctx: ctx({ signoff: { id: '9', name: 'Sam' } }), case: open }, helpers); assert.strictEqual(r2.ok, true);
});
t('hourly: status is needed for every die; weights must be numbers', () => {
  const r = S.check(def, stage('hourly'), { values: { hour: 2 }, rows: { dies: { A: { status: '' }, B: { status: 'Running', weights: ['abc', '0.03'] } } }, ctx: ctx(), case: open }, helpers);
  assert.ok(r.errors.some(e => e.row === 'A' && /Status/.test(e.msg))); assert.ok(r.errors.some(e => e.row === 'B' && /must be a number/.test(e.msg)));
});
// what the OLD page's doHour would have written, rebuilt here from its own rules, to prove the shapes match
const NODATA = ['Idle / down', 'Start up', 'Scrapping'];
function oldHour(rows, hour, signoff) {
  return dies.map(d => { const r = rows[d.letter], bad = helpers.weightIssues({ row: r }).concat(r.color === 'Fail' && !NODATA.includes(r.status) ? ['colour check failed'] : []).concat(r.gauge === 'Fail' && !NODATA.includes(r.status) ? ['gauge check failed'] : []);
    return { t: 'hourly', shiftId: 'T1-abc', runId: 'T1-abc-1', hour, die: d.letter, status: r.status, color: NODATA.includes(r.status) ? '' : r.color, length: NODATA.includes(r.status) ? '' : r.length, gauge: NODATA.includes(r.status) ? '' : r.gauge, speed: NODATA.includes(r.status) ? '' : (r.speed || ''), weights: NODATA.includes(r.status) ? r.weights.map(() => '') : r.weights, sup: bad.length && signoff ? signoff : null }; });
}
t('hourly: entries match the old page (running dies)', () => {
  const so = { id: '9', name: 'Sam' }, out = S.build(def, stage('hourly'), { values: { hour: 2 }, rows: { dies: hourlyRows }, ctx: ctx({ signoff: so }), case: open }, helpers);
  const old = oldHour(hourlyRows, 2, so); assert.strictEqual(out.length, 2);
  out.forEach((e, i) => { const { at, discrepancy, ...rest } = e; assert.deepStrictEqual(rest, old[i]); });
  assert.strictEqual(out[0].discrepancy.length, 0); assert.strictEqual(out[1].discrepancy.length, 2);
});
t('hourly: a die that is down saves blank readings, like the old page', () => {
  const rows = { A: { status: 'Idle / down', color: 'OK', weights: ['0.03'] }, B: { status: 'Start up', weights: ['0.03', '0.04'] } };
  const r = S.check(def, stage('hourly'), { values: { hour: 1 }, rows: { dies: rows }, ctx: ctx(), case: open }, helpers); assert.strictEqual(r.ok, true, JSON.stringify(r.errors));
  const out = S.build(def, stage('hourly'), { values: { hour: 1 }, rows: { dies: rows }, ctx: ctx(), case: open }, helpers);
  assert.deepStrictEqual([out[0].color, out[0].weights, out[1].weights, out[1].sup], ['', [''], ['', ''], null]);
});
t('changeover: partial racks only for dies with pieces left, then a summary and the new run', () => {
  const c = ctx({ made: [{ die: 'A', racks: 3 }], newRunId: 'T1-abc-2', newRunPri: 2, newDies: [{ letter: 'A' }], noCarry: [] });
  const input = { values: { npri: 2 }, rows: { dies: { A: { pieces: '12' }, B: { pieces: '0' } } }, ctx: c, case: open };
  assert.strictEqual(S.check(def, stage('changeover'), input, helpers).ok, true);
  const out = S.build(def, stage('changeover'), input, helpers);
  assert.deepStrictEqual(out.map(e => e.t), ['partial', 'run-summary', 'run']); assert.strictEqual(out[0].id, 'T1-abc-1-p-A'); assert.strictEqual(out[0].pieces, 12); assert.strictEqual(out[2].runId, 'T1-abc-2');
  assert.strictEqual(S.check(def, stage('changeover'), { values: { npri: 2 }, rows: { dies: { A: { pieces: '12' } } }, ctx: c, case: open }, helpers).ok, false);
});
t('end: caliper and every die count needed; writes endCounts like the old page', () => {
  const c = ctx({ made: [] }), bad = S.check(def, stage('end'), { values: {}, rows: { dies: { A: { pieces: '' } } }, ctx: c, case: open }, helpers); assert.ok(!bad.ok);
  const input = { values: { cale: 'Yes', mhe: '812.5', hand: { raw: '1002', id: '1002', name: 'Bo', label: 'Bo' } }, rows: { dies: { A: { pieces: '40' }, B: { pieces: '0' } } }, ctx: c, case: open };
  assert.strictEqual(S.check(def, stage('end'), input, helpers).ok, true);
  const out = S.build(def, stage('end'), input, helpers), end = out[1];
  assert.deepStrictEqual(out.map(e => e.t), ['run-summary', 'shift-end']);
  assert.deepStrictEqual(end, { t: 'shift-end', shiftId: 'T1-abc', line: 'Line 3', machineEnd: '812.5', caliperOff: 'Yes', handoverTo: 'Bo', at: '2026-12-11T08:00:00',
    endCounts: [{ key: 'k1', die: 'A', number: 'V816', length: '12 ft', colour: 'White', pieces: 40 }, { key: 'k2', die: 'B', number: 'V819', length: '12 ft', colour: 'White', pieces: 0 }] });
});
t('lookup field: saves the KEY (and only the kept columns), checks not-found and required', () => {
  const O = require('./fp-form-ops.js'); let d = O.newRecordForm('rk', 'Rack check'); const r = O.addField(d, 'main', 'fields', 'lookup'); d = O.updateField(r.def, 'main', 'fields', r.name, { required: true, keep: ['number'], show: ['number'] }).def; const st = d.stages[0];
  const input = v => ({ values: { who: { id: '1001', name: 'Ann', raw: '1001' }, [r.name]: v }, rows: {}, ctx: { now: '2026-12-11T08:00:00', term: 'T1', key: '', collections: {} }, case: null });
  assert.ok(!S.check(d, st, input(null), {}).ok); assert.ok(!S.check(d, st, input({ raw: '999', key: null }), {}).ok);
  assert.ok(/not found/.test(S.check(d, st, input({ raw: '999', key: null }), {}).errors[0].msg));
  const ok = input({ raw: '501', key: '501', keep: { number: 'V816', colour: 'White' } }); assert.ok(S.check(d, st, ok, {}).ok);
  const e = S.build(d, st, ok, {})[0]; assert.strictEqual(e.x[r.name], '501'); assert.strictEqual(e.x[r.name + '_number'], 'V816'); assert.ok(!(r.name + '_colour' in e.x));
});
t('rules: show only when, required when, several conditions, hidden answers are not saved', () => {
  const O = require('./fp-form-ops.js'); let d = O.newRecordForm('rl', 'Rules'); const st0 = () => d.stages[0];
  st0().fields.push({ name: 'res', type: 'choice', label: 'Result', options: ['Pass', 'Fail'], custom: true }, { name: 'why', type: 'text', label: 'Why', custom: true, when: { field: 'res', eq: 'Fail' }, requiredWhen: { field: 'res', eq: 'Fail' } }, { name: 'sz', type: 'number', label: 'Size', custom: true, when: [{ field: 'res', eq: 'Fail' }, { field: 'why', filled: true }] });
  const inp = v => ({ values: Object.assign({ who: { id: '1', name: 'A', raw: '1' } }, v), rows: {}, ctx: { now: '2026-12-11T08:00:00', term: 'T', key: '', collections: {} }, case: null }), st = st0();
  assert.ok(S.check(d, st, inp({ res: 'Pass' }), {}).ok);                       // why is hidden, so not required
  assert.ok(!S.check(d, st, inp({ res: 'Fail' }), {}).ok);                       // shown and required
  assert.ok(S.check(d, st, inp({ res: 'Fail', why: 'Dented' }), {}).ok);
  const e = S.build(d, st, inp({ res: 'Pass', why: 'stale', sz: 5 }), {})[0]; assert.deepStrictEqual(e.x, { res: 'Pass' });      // hidden answers are dropped
  const e2 = S.build(d, st, inp({ res: 'Fail', why: 'Dented', sz: 5 }), {})[0]; assert.deepStrictEqual(e2.x, { res: 'Fail', why: 'Dented', sz: 5 });
  assert.ok(S.holds({ field: 'p', eq: '501' }, { values: { p: { key: '501' } } })); assert.ok(S.holds({ field: 'm', in: ['a'] }, { values: { m: ['a', 'b'] } })); assert.ok(S.holds({ field: 'n', gte: 5 }, { values: { n: '5' } })); assert.ok(!S.holds({ field: 'n', lt: 5 }, { values: { n: '' } }));
});
t('calculated field: formula, blanks, division by zero, limits, saved as number', () => {
  const E = S.evalFormula; assert.strictEqual(E('a * b + 2', { a: '3', b: 4 }), 14); assert.strictEqual(E('(a + b) / 2', { a: 1, b: 2 }), 1.5); assert.strictEqual(E('round(a / 3, 2)', { a: 1 }), 0.33); assert.strictEqual(E('max(a, b) - min(a, b)', { a: 9, b: 4 }), 5); assert.strictEqual(E('-a + abs(-2)', { a: 1 }), 1);
  assert.strictEqual(E('a + b', { a: 1 }), null); assert.strictEqual(E('a / b', { a: 1, b: 0 }), null); assert.strictEqual(E('a +', { a: 1 }), null); assert.strictEqual(E('a b', { a: 1, b: 1 }), null); assert.strictEqual(E('evil(1)', {}), null); assert.deepStrictEqual(S.formulaFields('round(a * b, 1) + c'), ['a', 'b', 'c']);
  const O = require('./fp-form-ops.js'); let d = O.newRecordForm('cl', 'Calc'); d.stages[0].fields.push({ name: 'w', type: 'number', label: 'Weight', custom: true }, { name: 'l', type: 'number', label: 'Length', custom: true }, { name: 'wpf', type: 'calc', label: 'lb/ft', formula: 'w / l', decimals: 3, min: 0.027, max: 0.033, custom: true });
  const st = d.stages[0], inp = v => ({ values: Object.assign({ who: { id: '1', name: 'A', raw: '1' } }, v), rows: {}, ctx: { now: '2026-12-11T08:00:00', term: 'T', key: '', collections: {} }, case: null });
  assert.strictEqual(S.calcsOf(st, { w: 3.6, l: 120 }).wpf, 0.03); assert.ok(S.check(d, st, inp({ w: 3.6, l: 120 }), {}).ok); assert.ok(!S.check(d, st, inp({ w: 5, l: 120 }), {}).ok); assert.ok(S.check(d, st, inp({}), {}).ok);
  assert.strictEqual(S.build(d, st, inp({ w: 3.6, l: 120 }), {})[0].x.wpf, 0.03);
});
t('several screens + table of rows: checks per screen and row, one entry per row', () => {
  const O = require('./fp-form-ops.js'); let d = O.newRecordForm('ms', 'Multi'); d = O.addStage(d, 'Readings').def; d = O.addTable(d, 's1').def; const add = (stg, g, ty, p) => { const r = O.addField(d, stg, g, ty); d = r.def; d = O.updateField(d, stg, g, r.name, p).def; return r.name; };
  const line = add('main', 'fields', 'text', { name: 'lineno', label: 'Line', required: true }), serial = add('s1', 'rows', 'text', { name: 'serial', label: 'Serial', required: true }), wt = add('s1', 'rows', 'number', { name: 'wt', label: 'Weight', min: 1, max: 9 }), note = add('s1', 'rows', 'text', { name: 'why', label: 'Why', when: { field: 'wt', gt: 5 }, requiredWhen: { field: 'wt', gt: 5 } });
  d = O.updateTable(d, 's1', { minRows: 1, maxRows: 3 }).def;
  const inp = (v, rows) => ({ values: Object.assign({ who: { id: '1', name: 'A', raw: '1' } }, v), rows, ctx: { now: '2026-12-11T08:00:00', term: 'T', subId: 'SUB1' } });
  let c = S.checkRecord(d, inp({}, [])); assert.ok(!c.ok); assert.ok(c.errors.some(e => e.stage === 'main') && c.errors.some(e => e.stage === 's1' && /at least 1/.test(e.msg)));
  c = S.checkRecord(d, inp({ lineno: '3' }, [{ serial: '501', wt: '6' }])); assert.ok(!c.ok); assert.strictEqual(c.errors[0].row, 1); assert.strictEqual(c.errors[0].stage, 's1');   // Why is required for a heavy row
  c = S.checkRecord(d, inp({ lineno: '3' }, [{ serial: '501', wt: '6', why: 'x' }, { serial: '', wt: '' }])); assert.ok(c.ok, JSON.stringify(c.errors));     // the blank row is ignored
  c = S.checkRecord(d, inp({ lineno: '3' }, [{ serial: '1', wt: '1' }, { serial: '2', wt: '2' }, { serial: '3', wt: '3' }, { serial: '4', wt: '4' }])); assert.ok(/at most 3/.test(c.errors[0].msg));
  c = S.checkRecord(d, inp({ lineno: '3' }, [{ serial: '1', wt: '99' }])); assert.ok(!c.ok && /above 9/.test(c.errors[0].msg));
  const out = S.buildRecord(d, inp({ lineno: '3' }, [{ serial: '501', wt: '4', why: 'stale' }, { serial: '502', wt: '6', why: 'Heavy' }]));
  assert.strictEqual(out.length, 2); assert.deepStrictEqual(out.map(e => e.row), [1, 2]); assert.strictEqual(out[0].t, 'ms'); assert.strictEqual(out[0].operatorId, '1'); assert.strictEqual(out[0].sub, 'SUB1'); assert.strictEqual(out[0].rows, 2);
  assert.deepStrictEqual(out[0].x, { lineno: '3', serial: '501', wt: 4 }); assert.deepStrictEqual(out[1].x, { lineno: '3', serial: '502', wt: 6, why: 'Heavy' });
  const solo = S.buildRecord(d, inp({ lineno: '3' }, [])); assert.strictEqual(solo.length, 1); assert.deepStrictEqual(solo[0].x, { lineno: '3' }); assert.strictEqual(solo[0].row, undefined);
});
t('table calculation: per row, uses the screen answers, limits apply, saved as a number', () => {
  const O = require('./fp-form-ops.js'); let d = O.newRecordForm('rc', 'Row calc'); d = O.addStage(d, 'Rows').def; d = O.addTable(d, 's1').def; const mk = (stg, g, ty, p) => { const r = O.addField(d, stg, g, ty); d = O.updateField(r.def, stg, g, r.name, p).def; return r.name; };
  mk('main', 'fields', 'number', { name: 'len', label: 'Length' }); mk('s1', 'rows', 'number', { name: 'w', label: 'Weight' }); mk('s1', 'rows', 'calc', { name: 'wpf', label: 'lb/ft', formula: 'w / len', decimals: 3, min: 0.027, max: 0.033 });
  const inp = (rows) => ({ values: { who: { id: '1', name: 'A', raw: '1' }, len: 120 }, rows, ctx: { now: '2026-12-11T08:00:00', term: 'T', subId: 'S' } });
  assert.strictEqual(S.rowCalcs(d.stages[1].rows, { len: 120 }, { w: 3.6 }).wpf, 0.03); assert.strictEqual(S.rowCalcs(d.stages[1].rows, {}, { w: 3.6 }).wpf, null);
  assert.ok(S.checkRecord(d, inp([{ w: 3.6 }, { w: 3.7 }])).ok); const bad = S.checkRecord(d, inp([{ w: 3.6 }, { w: 5 }])); assert.ok(!bad.ok); assert.strictEqual(bad.errors[0].row, 2);
  const out = S.buildRecord(d, inp([{ w: 3.6 }, { w: 3.7 }])); assert.deepStrictEqual(out.map(e => e.x.wpf), [0.03, 0.031]); assert.strictEqual(out[0].x.w, 3.6);
});
t('scan field: the whole answer must match the expected format', () => {
  const O = require('./fp-form-ops.js'); let d = O.newRecordForm('sc', 'Scan'); const r = O.addField(d, 'main', 'fields', 'scan'); d = O.updateField(r.def, 'main', 'fields', r.name, { name: 'code', pattern: 'RK[0-9]{4}', patternHint: 'Scan a rack label (RK and four digits)', required: true }).def;
  const inp = v => ({ values: { who: { id: '1', name: 'A', raw: '1' }, code: v }, rows: [], ctx: { now: '2026-12-11T08:00:00', term: 'T' } });
  assert.ok(S.checkRecord(d, inp('RK1234')).ok); assert.ok(S.checkRecord(d, inp(' RK1234 ')).ok); const bad = S.checkRecord(d, inp('RK12345')); assert.ok(!bad.ok); assert.ok(/Scan a rack label/.test(bad.errors[0].msg)); assert.ok(!S.checkRecord(d, inp('xRK1234')).ok); assert.ok(!S.checkRecord(d, inp('')).ok);
});
t('a graded number records a value outside its limits as a Fail instead of refusing it', () => {
  const O = require('./fp-form-ops.js'); let d = O.newRecordForm('qc', 'QC'); d = d.def || d; let r = O.addField(d, 'main', 'fields', 'number');
  const nm = r.def.stages[0].fields.slice(-1)[0].name; d = O.updateField(r.def, 'main', 'fields', nm, { name: 'shrink', label: 'Shrinkage', max: 2.4 }).def;
  const inp = v => ({ values: { who: { id: '1', name: 'A', raw: '1' }, shrink: v }, rows: [], ctx: { now: '2026-12-14T08:00:00', term: 'T' } });
  assert.ok(!S.checkRecord(d, inp('3.2')).ok, 'ungraded: refused');
  const g = O.updateField(d, 'main', 'fields', 'shrink', { grade: true }); assert.ok(!g.error, g.error); d = g.def;
  assert.ok(S.checkRecord(d, inp('3.2')).ok, 'graded: accepted');
  assert.strictEqual(S.buildRecord(d, inp('3.2'))[0].x.shrink_result, 'Fail'); assert.strictEqual(S.buildRecord(d, inp('3.2'))[0].x.shrink, 3.2);
  assert.strictEqual(S.buildRecord(d, inp('2.4'))[0].x.shrink_result, 'Pass'); assert.ok(!S.checkRecord(d, inp('abc')).ok, 'still must be a number');
  const f = d.stages[0].fields.find(x => x.name === 'shrink'); assert.strictEqual(S.gradeOf(f, ''), null); assert.strictEqual(S.gradeOf({ type: 'number', grade: true }, 5), null);
  assert.strictEqual(S.gradeOf({ type: 'number', grade: true, min: 1 }, 0.5), 'Fail'); assert.strictEqual(S.gradeOf({ type: 'number', min: 1 }, 0.5), null);
  const off = O.updateField(d, 'main', 'fields', 'shrink', { grade: false }).def; assert.ok(!('grade' in off.stages[0].fields.find(x => x.name === 'shrink')));
});
t('a required look-up that allows a typed value accepts one that is not in the list', () => {
  const f = { name: 'p', type: 'lookup', source: 'parts', required: true, custom: true }, d = { stages: [{ id: 'main', fields: [f], saves: [{ t: 'x', map: {} }] }] };
  const inp = v => ({ values: { p: v }, rows: [], ctx: { now: 'n' } });
  assert.ok(!S.checkRecord(d, inp({ raw: '818-BLK' })).ok, 'not free: refused'); f.free = true;
  assert.ok(S.checkRecord(d, inp({ raw: '818-BLK' })).ok); assert.ok(!S.checkRecord(d, inp({ raw: '' })).ok); assert.ok(!S.checkRecord(d, inp(null)).ok);
});
t('a pre-filled table row counts only once something else in it is filled in', () => {
  const d = { fp: 'staged', v: 1, id: 't', kind: 'record', stream: 'form:t', stages: [{ id: 'main', fields: [], saves: [{ t: 't', primary: true, map: {} }],
    rows: { minRows: 1, prefill: 'line', fields: [{ name: 'line', type: 'lookup', source: 'lines', required: true }, { name: 'ok', type: 'choice', options: ['Yes', 'No'], required: true }] } }] };
  const L = k => ({ raw: k, key: k, label: k }), inp = rows => ({ values: {}, rows: rows, ctx: { now: 'n' } });
  assert.ok(!S.checkRecord(d, inp([{ line: L('1') }, { line: L('2') }])).ok, 'only pre-filled rows: the table still needs a row');
  const two = inp([{ line: L('1'), ok: 'Yes' }, { line: L('2') }, { line: L('3'), ok: 'No' }]);
  assert.ok(S.checkRecord(d, two).ok); const out = S.buildRecord(d, two); assert.strictEqual(out.length, 2, 'untouched line is not saved');
  delete d.stages[0].rows.prefill; assert.ok(!S.checkRecord(d, two).ok, 'without pre-fill the half-filled row is checked as before');
});
t('earlier date and time: empty means now; a past time is kept to the minute; future and half-filled are refused', () => {
  const now = '2026-12-14T13:05:20';
  assert.deepStrictEqual(S.earlier('', now), { ok: true, at: null }); assert.deepStrictEqual(S.earlier(null, now), { ok: true, at: null });
  assert.deepStrictEqual(S.earlier('2026-12-13T22:15', now), { ok: true, at: '2026-12-13T22:15:00' });
  assert.strictEqual(S.earlier('2026-12-14T13:05', now).ok, true); assert.strictEqual(S.earlier('2026-12-14T13:06', now).ok, false); assert.strictEqual(S.earlier('2027-01-01T00:00', now).ok, false);
  assert.strictEqual(S.earlier('2026-12-13', now).ok, false);
});
console.log(n + ' passed' + (process.exitCode ? ', some FAILED' : ''));
