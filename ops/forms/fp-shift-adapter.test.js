// node ops/forms/fp-shift-adapter.test.js  - a whole shift played through the engine and the adapter, no screen, no network
const assert = require('assert'), fs = require('fs'), path = require('path'), S = require('./fp-staged.js'), A = require('./fp-shift-adapter.js'), P = require('./fp-shift-pure.js'), def = require('./shift-sheet.form.json');
let n = 0; const t = async (name, fn) => { try { await fn(); n++; console.log('ok   ' + name); } catch (e) { console.log('FAIL ' + name + '\n     ' + e.stack.split('\n').slice(0, 3).join('\n     ')); process.exitCode = 1; } };
const stage = id => def.stages.find(s => s.id === id);
const need = (pri, number, extra) => Object.assign({ line: 'Line 3', priority: pri, number, length: '12 ft', colour: 'White', cuts: 1 }, extra);
const state = { line: 'Line 3', term: 'T1', needs: [need(1, 'V816'), need(1, 'V819', { cuts: 2 }), need(2, 'V900', { colour: 'Black' })], entries: [], feed: { racks: [] }, ledger: null,
  raw: { plants: { TX: { parts: { V816: { lbft: 0.03, min: 0.027, max: 0.033 }, V819: { lbft: 0.057, min: 0.05, max: 0.063 } } } } }, cust: null, cfg: { shifts: P.DEFAULT_SHIFTS, weightLimits: {}, nominals: {} }, ops: { operators: {} } };
let seq = 0;
const save = (entries) => entries.forEach(e => { state.entries.push(Object.assign({ id: 'e' + (++seq) }, e)); });
const helpers = () => A.makeHelpers(state);
async function addPeople() {
  const salt = 'abc', h = await A.pinHash(salt, '4321');
  state.ops = { operators: { 1001: { name: 'Ann', role: 'operator' }, 1002: { name: 'Bo', role: 'trainee' }, 9: { name: 'Sam', role: 'supervisor', pin: { s: salt, h } }, 8: { name: 'Kim', role: 'supervisor' } } };
}
function run(stageId, draft) {
  const st = stage(stageId), ctx = A.contextFor(stageId, state, draft), open = S.openCase(def, state.entries, state.line);
  const input = { values: draft.values || {}, rows: draft.rows || {}, ctx, case: open }, why = S.stageAllowed(def, st, open), r = S.check(def, st, input, helpers());
  return { st, ctx, input, why, r };
}
(async () => {
  await addPeople();
  await t('people: badge prefix is stripped, unknown ID is flagged, trainee role carried', () => {
    assert.strictEqual(A.personOf('FP1001', state).name, 'Ann'); assert.strictEqual(A.personOf('777', state).id, ''); assert.strictEqual(A.personOf('1002', state).role, 'trainee');
  });
  await t('supervisor sign-off: right PIN ok, wrong PIN no, no-PIN supervisor ok, operator refused', async () => {
    assert.ok((await A.verifySignoff(state, '9', '4321')).ok); assert.ok(!(await A.verifySignoff(state, '9', '0000')).ok);
    assert.ok((await A.verifySignoff(state, '8', '')).ok); assert.ok(!(await A.verifySignoff(state, '1001', '')).ok); assert.ok(!(await A.verifySignoff(state, '555', '')).ok);
  });
  await t('start: an unknown badge is refused, a known one starts the shift', () => {
    let d = { values: { crew: 'Day', pri: 1, badge: A.personOf('555', state), cal: 'Yes' } }, x = run('start', d); assert.ok(x.r.errors.some(e => /not found/.test(e.msg)));
    d = { values: { crew: 'Day', pri: 1, badge: A.personOf('1001', state), cal: 'Yes' } }; x = run('start', d); assert.strictEqual(x.why, ''); assert.ok(x.r.ok, JSON.stringify(x.r.errors));
    assert.deepStrictEqual(x.ctx.collections.dies.map(d => d.letter), ['A', 'B']);
    save(S.build(def, x.st, x.input, helpers()));
    const sh = S.openCase(def, state.entries, 'Line 3'); assert.ok(sh && sh.operatorName === 'Ann' && sh.runId.endsWith('-1') && sh.dies.length === 2 && sh.dies[0].nom === 0.03 && sh.pri === 1);
    assert.ok(S.stageAllowed(def, stage('start'), sh), 'cannot start twice');
  });
  await t('hourly: weight out of range blocks Save until a supervisor signs; the entries say who', async () => {
    const rows = { A: { status: 'Running', color: 'OK', gauge: 'OK', length: '144', speed: '1', weights: ['0.040'] }, B: { status: 'Running', color: 'OK', gauge: 'OK', length: '144', speed: '1', weights: ['0.057', '0.058'] } };
    const d = { values: { hour: 1 }, rows: { dies: rows } }; let x = run('hourly', d);
    assert.ok(!x.r.ok); assert.deepStrictEqual(x.r.signoff, ['A: weight 1 over 0.033']);
    const bad = await A.verifySignoff(state, '9', '1'); assert.ok(!bad.ok);
    const good = await A.verifySignoff(state, '9', '4321'); d.signoff = good.who; x = run('hourly', d); assert.ok(x.r.ok, JSON.stringify(x.r.errors));
    const out = S.build(def, x.st, x.input, helpers()); assert.strictEqual(out.length, 2);
    assert.deepStrictEqual([out[0].die, out[0].sup, out[0].discrepancy, out[1].sup, out[0].runId], ['A', { id: '9', name: 'Sam', dept: '' }, ['weight 1 over 0.033'], null, state.entries.find(e => e.t === 'shift-start').runId]);
    save(out);
  });
  await t('hourly: a die with two cuts needs two weights counted, idle dies need no readings', () => {
    const rows = { A: { status: 'Idle / down' }, B: { status: 'Running', color: 'OK', gauge: 'OK', weights: ['0.057'] } };
    const x = run('hourly', { values: { hour: 2 }, rows: { dies: rows } }); assert.ok(x.r.ok, 'a missing weight is allowed, as on the old page: ' + JSON.stringify(x.r.errors));
    rows.B.weights = ['0.057', 'abc']; assert.ok(run('hourly', { values: { hour: 2 }, rows: { dies: rows } }).r.errors.some(e => e.row === 'B' && /Weight lb\/ft 2 must be a number/.test(e.msg)));
    rows.B.weights = ['0.057', '0.058']; const y = run('hourly', { values: { hour: 2 }, rows: { dies: rows } }); assert.ok(y.r.ok, JSON.stringify(y.r.errors));
  });
  await t('changeover: counts left become partial racks, new run starts on the next order', () => {
    const d = { values: { npri: 2 }, rows: { dies: { A: { pieces: '25' }, B: { pieces: '0' } } } }, x = run('changeover', d); assert.ok(x.r.ok, JSON.stringify(x.r.errors));
    const out = S.build(def, x.st, x.input, helpers()); assert.deepStrictEqual(out.map(e => e.t), ['partial', 'run-summary', 'run']);
    assert.strictEqual(out[2].pri, 2); assert.strictEqual(out[2].dies[0].number, 'V900'); assert.ok(out[2].runId.endsWith('-2')); save(out);
    assert.strictEqual(P.currentRun(state.entries, S.openCase(def, state.entries, 'Line 3').shiftId).dies[0].number, 'V900');
  });
  await t('end: closes the shift; the next start offers the parts left, orphaning the ones that do not fit', () => {
    const d = { values: { cale: 'Yes', mhe: '10.5', hand: A.personOf('1002', state) }, rows: { dies: { A: { pieces: '40' } } } }, x = run('end', d); assert.ok(x.r.ok, JSON.stringify(x.r.errors));
    const out = S.build(def, x.st, x.input, helpers()); assert.strictEqual(out[1].handoverTo, 'Bo'); assert.strictEqual(out[1].endCounts[0].pieces, 40); save(out);
    assert.strictEqual(S.openCase(def, state.entries, 'Line 3'), null);
    // next shift on order 1: the 40 pieces are V900, which is not in order 1, so they cannot be adopted and are kept as a partial rack
    const d2 = { values: { crew: 'Night', pri: 1, badge: A.personOf('1001', state), cal: 'No' } }, y = run('start', d2);
    assert.strictEqual(y.ctx.collections.orphans.length, 1); assert.strictEqual(y.ctx.collections.orphans[0].why, 'the order changed');
    const o2 = S.build(def, y.st, y.input, helpers()); assert.deepStrictEqual(o2.map(e => e.t), ['partial', 'shift-start']); assert.strictEqual(o2[1].carry[0].use, 'orphan');
  });
  await t('partial racks: an open partial of the same part is offered at the next start, and leaves the list only when adopted', () => {
    const open = P.openPartials(state.entries); assert.ok(open.some(p => p.pieces === 25 && !p.waiting), JSON.stringify(open)); assert.ok(open.some(p => p.pieces === 40 && p.waiting));
    const d2 = { values: { crew: 'Night', pri: 1, badge: A.personOf('1001', state), cal: 'No' }, carry: {} }; let y = run('start', d2);
    const pi = y.ctx.plan.find(p => p.partial); assert.ok(pi && pi.pieces === 25 && pi.fits, JSON.stringify(y.ctx.plan)); assert.ok(!y.ctx.carry.some(c => c.partial), 'not adopted unless the operator says so');
    state.partialGone = {}; state.partialGone[pi.partial] = 1; assert.ok(!run('start', d2).ctx.plan.some(p => p.partial), 'removed in the Partial racks check: not offered'); state.partialGone = {};
    d2.carry[pi.key] = 'adopt'; y = run('start', d2); const out = S.build(def, y.st, y.input, helpers()), st = out.find(e => e.t === 'shift-start');
    assert.ok(st.carry.some(c => c.partial === pi.partial && c.use === 'adopt' && c.pieces === 25 && c.die === pi.die), JSON.stringify(st.carry)); save(out);
    const after = P.openPartials(state.entries); assert.ok(!after.some(p => p.id === pi.partial), 'adopted: gone from the list'); assert.ok(after.some(p => p.pieces === 40 && !p.waiting), 'the 40 that did not fit are now an open partial');
  });
  await t('claim: unclaimed racks of this line can be taken or left, once', () => {
    state.entries = []; seq = 0; const d0 = { values: { crew: 'Day', pri: 1, badge: A.personOf('1001', state), cal: 'Yes' } }, s0 = run('start', d0); save(S.build(def, s0.st, s0.input, helpers()));
    const at = P.isoLocal(new Date(Date.now() + 60000)); state.feed = { racks: [{ serial: 7, number: 'V816', length: '12 ft', colour: 'White', counted: true, at }, { serial: 8, number: 'V816', length: '12 ft', colour: 'White', counted: true, at, line: 'Line 1' }, { serial: 9, number: 'V999', length: '1', colour: 'x', counted: true, at }] };
    const x = run('claim', { claims: { 7: true } }); assert.deepStrictEqual(x.ctx.collections.unclaimed.map(r => r.serial), [7]);
    const out = S.build(def, x.st, x.input, helpers()); assert.deepStrictEqual(out.map(e => [e.t, e.serial, e.operatorName]), [['rack-claim', 7, 'Ann']]); save(out);
    assert.strictEqual(run('claim', { claims: {} }).ctx.collections.unclaimed.length, 0);
  });
  await t('fp-shift-pure.js still matches the page it was generated from', () => {
    const { execFileSync } = require('child_process'); execFileSync(process.execPath, [path.join(__dirname, 'make-shift-pure.js'), '--check']);
  });
  console.log(n + ' passed' + (process.exitCode ? ', some FAILED' : ''));
})();
