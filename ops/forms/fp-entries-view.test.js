// node ops/forms/fp-entries-view.test.js
const assert = require('assert'), EV = require('./fp-entries-view.js');
let n = 0; const t = (name, fn) => { try { fn(); n++; console.log('ok   ' + name); } catch (e) { console.log('FAIL ' + name + '\n     ' + e.message); process.exitCode = 1; } };
const E = [
  { id: 'a', at: '2026-12-09T08:00:00', operatorName: 'Ann', term: 'T1', x: { rack: '501', result: 'Pass', tags: ['burr', 'dent'] } },
  { id: 'b', at: '2026-12-10T09:00:00', operatorName: 'Bo', term: 'T2', x: { rack: '501', result: 'Fail' } },
  { id: 'c', at: '2026-12-11T07:00:00', operatorName: 'Ann', term: 'T1', x: { rack: '502', result: 'Pass' } },
  { id: 'd', at: '2026-12-11T07:00:00', operatorName: 'Ann', term: 'T1', x: { result: 'Pass' } }];
t('newest first; ties keep the later one first', () => assert.deepStrictEqual(EV.select(E).map(e => e.id), ['d', 'c', 'b', 'a']));
t('search: every word, across names, terminal and answers (lists too)', () => { assert.deepStrictEqual(EV.select(E, { q: 'ann pass' }).map(e => e.id), ['d', 'c', 'a']); assert.deepStrictEqual(EV.select(E, { q: 'DENT' }).map(e => e.id), ['a']); assert.deepStrictEqual(EV.select(E, { q: 't2' }).map(e => e.id), ['b']); assert.deepStrictEqual(EV.select(E, { q: 'nope' }), []); });
t('date range is by day, both ends included', () => { assert.deepStrictEqual(EV.select(E, { from: '2026-12-10', to: '2026-12-10' }).map(e => e.id), ['b']); assert.deepStrictEqual(EV.select(E, { from: '2026-12-10' }).map(e => e.id), ['d', 'c', 'b']); assert.deepStrictEqual(EV.select(E, { to: '2026-12-09' }).map(e => e.id), ['a']); });
t('latest per answer: newest entry for each value, entries without it left out', () => { assert.deepStrictEqual(EV.select(E, { latest: 'rack' }).map(e => e.id), ['c', 'b']); assert.deepStrictEqual(EV.select(E, { latest: 'rack', q: 'pass' }).map(e => e.id), ['c', 'a']); });
t('csv: quoted, one line per entry, lists joined', () => { const c = EV.csv([E[0]], [{ name: 'rack', label: 'Rack' }, { name: 'tags', label: 'Tags' }]).split('\r\n'); assert.strictEqual(c[0], '"When","By ID","By","Terminal","Row","Rack","Tags"'); assert.strictEqual(c[1], '"2026-12-09T08:00:00","","Ann","T1","","501","burr, dent"'); });
t('summary: numbers (min/avg/max, outside limits), counts per answer, entries per day', () => {
  const N = [{ at: '2026-12-09T08:00', x: { w: 3.0, r: 'Pass', t: ['a', 'b'] } }, { at: '2026-12-10T08:00', x: { w: 5, r: 'Fail', t: ['a'] } }, { at: '2026-12-10T09:00', x: { w: '4', r: 'Pass' } }, { at: '2026-12-11T09:00', x: { r: 'Pass' } }];
  const s = EV.summarize(N, { name: 'w', type: 'number', min: 3.5, max: 4.5 }); assert.strictEqual(s.count, 3); assert.strictEqual(s.min, 3); assert.strictEqual(s.max, 5); assert.strictEqual(s.mean, 4); assert.strictEqual(s.last, 4); assert.strictEqual(s.outside, 2);
  assert.strictEqual(EV.summarize(N, { name: 'zz', type: 'number' }).count, 0);
  const c = EV.summarize(N, { name: 'r', type: 'choice' }); assert.deepStrictEqual(c.bars, [{ label: 'Pass', value: 3 }, { label: 'Fail', value: 1 }]); assert.strictEqual(EV.summarize(N, { name: 't', type: 'multi' }).bars[0].value, 2);
  const d = EV.summarize(N, null); assert.deepStrictEqual(d.bars, [{ label: '12-09', value: 1 }, { label: '12-10', value: 2 }, { label: '12-11', value: 1 }]);
});
console.log(n + ' passed');
