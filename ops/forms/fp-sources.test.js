// node ops/forms/fp-sources.test.js
const assert = require('assert'), S = require('./fp-sources.js');
let n = 0; const t = (name, fn) => Promise.resolve().then(fn).then(() => { n++; console.log('ok   ' + name); }, e => { console.log('FAIL ' + name + '\n     ' + e.stack.split('\n').slice(0, 3).join('\n     ')); process.exitCode = 1; });
const racks = [
  { serial: '501', number: 'V816', colour: 'White', pieces: 50, at: '2026-12-11T08:00:00', line: 'Line 3', counted: true, doomed: false },
  { serial: '502', number: 'V819', colour: 'Black', pieces: 20, at: '2026-12-11T09:00:00', line: 'Line 3', counted: false, doomed: false },
  { serial: '503', number: 'V816', colour: 'White', pieces: 5, at: '2026-12-11T10:00:00', line: 'Line 1', counted: false, doomed: true }];
const docs = {
  operators: { operators: { 1001: { name: 'Ann', role: 'operator' }, 9: { name: 'Sam', role: 'supervisor', pin: { s: 'x', h: 'secret' } } } },
  schedule: { needs: [{ line: 'Line 3', priority: 1, number: 'V816', colour: 'White' }, { line: 'Line 1', priority: 1, number: 'V900', colour: 'Black' }] },
  'profile-weights': { plants: { TX: { parts: { V816: { lbft: 0.03, min: 0.027, max: 0.033 } } } } }
};
const streams = {};
let ents = [
  { id: 'a', t: 'qc', at: '2026-12-11T08:00:00', operatorName: 'Ann', x: { serial: '501', result: 'Pass' } },
  { id: 'b', t: 'qc', at: '2026-12-11T09:00:00', operatorName: 'Bo', x: { serial: '501', result: 'Fail' } },
  { id: 'c', t: 'qc', at: '2026-12-11T09:30:00', operatorName: 'Bo', x: { serial: '502', result: 'Pass' } },
  { id: 'd', t: 'other', at: '2026-12-11T09:40:00', x: { serial: '503' } }];
const L = { getRacks: async () => racks.map(r => Object.assign({}, r)), getDoc: async k => docs[k] || null, entries: async s => s === 'form:qc' ? ents : (streams[s] || []), pull: async () => { } };
const R = S.create(L, { sources: { qc: { type: 'entries', stream: 'form:qc', entryKind: 't:qc'.slice(2), key: ['serial'], latest: true, fields: [] } }, maxAgeMs: 0 });
(async () => {
  await t('racks: all rows, key is serial', async () => { const r = await R.rows('racks'); assert.strictEqual(r.rows.length, 3); assert.strictEqual(r.rows[0]._key, '501'); });
  await t('where: eq / gt / yes / no / in / contains', async () => {
    assert.deepStrictEqual((await R.rows('racks', { where: [{ f: 'line', op: 'eq', v: 'line 3' }] })).rows.map(x => x.serial), ['501', '502']);
    assert.deepStrictEqual((await R.rows('racks', { where: [{ f: 'pieces', op: 'gt', v: 10 }] })).rows.map(x => x.serial), ['501', '502']);
    assert.deepStrictEqual((await R.rows('racks', { where: [{ f: 'counted', op: 'no' }, { f: 'doomed', op: 'no' }] })).rows.map(x => x.serial), ['502']);
    assert.deepStrictEqual((await R.rows('racks', { where: [{ f: 'serial', op: 'in', v: '501, 503' }] })).rows.map(x => x.serial), ['501', '503']);
    assert.deepStrictEqual((await R.rows('racks', { where: [{ f: 'colour', op: 'contains', v: 'LAC' }] })).rows.map(x => x.serial), ['502']);
  });
  await t('numbers compare as numbers, not text (9 < 10)', () => { assert.ok(S.test({ p: '9' }, { f: 'p', op: 'lt', v: '10' })); assert.ok(!S.test({ p: '' }, { f: 'p', op: 'lt', v: '10' })); });
  await t('sort and limit', async () => { const r = await R.rows('racks', { sort: [{ f: 'at', dir: 'desc' }], limit: 2 }); assert.deepStrictEqual(r.rows.map(x => x.serial), ['503', '502']); assert.strictEqual(r.total, 3); });
  await t('$ref pulls the value from the form; blank ref = no rows (or skipped with ifBlank)', async () => {
    const q = { where: [{ f: 'line', op: 'eq', v: '$values.line' }] };
    assert.deepStrictEqual((await R.rows('racks', Object.assign({ scope: { values: { line: 'Line 1' } } }, q))).rows.map(x => x.serial), ['503']);
    const none = await R.rows('racks', Object.assign({ scope: { values: {} } }, q)); assert.strictEqual(none.rows.length, 0); assert.ok(none.waiting);
    assert.strictEqual((await R.rows('racks', { scope: { values: {} }, where: [{ f: 'line', op: 'eq', v: '$values.line', ifBlank: 'skip' }] })).rows.length, 3);
    assert.deepStrictEqual((await R.rows('racks', { scope: { values: { r: { key: '502' } } }, where: [{ f: 'serial', op: 'eq', v: '$values.r' }] })).rows.map(x => x.serial), ['502']);
  });
  await t('get: exact key, case and FP forgiven, filter respected', async () => {
    assert.strictEqual((await R.get('racks', '501')).row.number, 'V816'); assert.strictEqual((await R.get('racks', 'FP502')).row.serial, '502');
    assert.strictEqual((await R.get('racks', '999')).row, null);
    const g = await R.get('racks', '503', { where: [{ f: 'doomed', op: 'no' }] }); assert.strictEqual(g.row, null); assert.ok(g.outside);
  });
  await t('find: exact key first, then every word', async () => {
    assert.deepStrictEqual((await R.find('racks', 'v816 white')).rows.map(x => x.serial), ['501', '503']);
    assert.strictEqual((await R.find('racks', '502')).rows[0].serial, '502');
    assert.strictEqual((await R.find('racks', '')).rows.length, 3);
  });
  await t('people never expose the PIN', async () => { const r = await R.rows('people'); assert.strictEqual(r.rows.length, 2); assert.ok(r.rows.every(x => !('pin' in x))); assert.strictEqual((await R.get('people', 'FP9')).row.name, 'Sam'); });
  await t('needs, parts, lines, shifts', async () => {
    assert.strictEqual((await R.rows('needs')).rows.length, 2);
    const p = (await R.rows('parts')).rows; assert.deepStrictEqual(p.map(x => x.part), ['V816', 'V900']); assert.strictEqual(p[0].min, 0.027);
    assert.deepStrictEqual((await R.rows('lines')).rows.map(x => x.line), ['Line 1', 'Line 3']);
    assert.strictEqual((await R.rows('shifts')).rows.length, 0);
  });
  await t('entries of another form: only that kind, latest per key', async () => {
    const r = await R.rows('qc'); assert.deepStrictEqual(r.rows.map(x => x.serial + ':' + x.result).sort(), ['501:Fail', '502:Pass']);
    assert.strictEqual((await R.get('qc', '501')).row.result, 'Fail'); assert.strictEqual((await R.get('qc', '501')).row._by, 'Bo');
  });
  await t('latest:false keeps every entry', async () => { const R2 = S.create(L, { sources: { qc: { type: 'entries', stream: 'form:qc', entryKind: 'qc', key: ['serial'], latest: false } }, maxAgeMs: 0 }); assert.strictEqual((await R2.rows('qc')).rows.length, 3); });
  await t('unknown source or failing source never throws', async () => {
    const u = await R.rows('nope'); assert.deepStrictEqual(u.rows, []); assert.ok(/no data source/.test(u.error));
    const bad = S.create({ getRacks: async () => { throw new Error('offline'); }, getDoc: async () => null }, { maxAgeMs: 0 }); const b = await bad.rows('racks'); assert.deepStrictEqual(b.rows, []); assert.ok(/offline/.test(b.error));
  });
  await t('a form cannot replace a built-in source', () => { const X = S.create(L, { sources: { racks: { type: 'entries', stream: 'x', key: ['a'] } } }); assert.strictEqual(X.describe('racks').type, 'racks'); });
  await t('describe and entriesSourceOf', () => {
    const d = R.describe('racks'); assert.deepStrictEqual(d.key, ['serial']); assert.ok(d.fields.some(f => f.name === 'colour'));
    const src = S.entriesSourceOf({ id: 'qc', title: 'QC', stream: 'form:qc', stages: [{ fields: [{ name: 'who', type: 'person' }, { name: 'result', type: 'choice', custom: true, label: 'Result' }], saves: [{ t: 'qc' }] }] }, { key: 'serial' });
    assert.strictEqual(src.stream, 'form:qc'); assert.strictEqual(src.entryKind, 'qc'); assert.ok(src.fields.some(f => f.name === 'result')); assert.strictEqual(S.catalogue({ qc: src }).length, 9);
  });
  await t('hold list: rows from the host document, each with its last confirmation and its last note that says something', async () => {
    let r = await R.rows('hold'); assert.ok(/not arrived/.test(r.error), 'no document yet is an error, never an empty list: ' + r.error);
    docs['qc-hold'] = { racks: [{ serial: '900', number: 'V816', name: 'Jamb', colour: 'White', pieces: 140, since: '2026-11-03T10:00:00' }, { serial: '901', number: 'V819', name: 'Sill', colour: 'Black', pieces: 60, since: '2026-12-01T10:00:00' }] };
    streams['form:qc-hold'] = [{ t: 'qc-hold', at: '2026-12-10T08:00:00', operatorName: 'Ann', x: { rack: '900', still: 'Yes', notes: 'bow, waiting on customer' } }, { t: 'qc-hold', at: '2026-12-12T08:00:00', operatorName: 'Bo', x: { rack: '900', still: 'Yes' } }];
    r = await R.rows('hold'); assert.strictEqual(r.error, null); assert.strictEqual(r.rows.length, 2);
    assert.deepStrictEqual([r.rows[0]._key, r.rows[0].confirmed, r.rows[0].confirmedBy, r.rows[0].notes], ['900', '2026-12-12T08:00:00', 'Bo', 'bow, waiting on customer']);
    assert.deepStrictEqual([r.rows[1].confirmed, r.rows[1].notes], ['', '']);
    streams['form:qc-hold'].push({ t: 'qc-hold', at: '2026-12-13T08:00:00', operatorName: 'Bo', x: { rack: '901', still: 'No' } });
    assert.strictEqual((await R.rows('hold')).rows.length, 2, 'the ERP decides what is on hold: a "No" does not remove a rack from this list');
  });
  await t('partial racks: open ones from the Shift sheet; one checked "No" (gone) leaves the list', async () => {
    streams.shift = [{ t: 'partial', id: 's1-p-a', line: 'Line 3', number: 'V816', length: '12 ft', colour: 'White', pieces: 25, why: 'changeover', at: '2026-12-11T10:00:00' },
      { t: 'partial', id: 's1-p-b', line: 'Line 1', number: 'V900', length: '12 ft', colour: 'Black', pieces: 40, why: 'the order changed', at: '2026-12-11T11:00:00' },
      { t: 'shift-start', shiftId: 's2', line: 'Line 3', at: '2026-12-12T06:00:00', carry: [{ key: 'v816|12ft|white', die: 'A', pieces: 25, use: 'adopt', partial: 's1-p-a' }] }];
    let r = await R.rows('partials'); assert.strictEqual(r.error, null); assert.deepStrictEqual(r.rows.map(x => x._key), ['s1-p-b'], 'the adopted one is gone');
    streams['form:partial-racks'] = [{ t: 'partial-racks', at: '2026-12-13T08:00:00', operatorName: 'Ann', x: { rack: 's1-p-b', still: 'Yes', notes: 'by dock 2' } }];
    r = await R.rows('partials'); assert.deepStrictEqual([r.rows[0].notes, r.rows[0].confirmedBy, r.rows[0].pieces], ['by dock 2', 'Ann', 40]);
    streams['form:partial-racks'].push({ t: 'partial-racks', at: '2026-12-14T08:00:00', operatorName: 'Ann', x: { rack: 's1-p-b', still: 'No', notes: 'scrapped' } });
    assert.strictEqual((await R.rows('partials')).rows.length, 0);
  });
  console.log(n + ' passed');
})();
