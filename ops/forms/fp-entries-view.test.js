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
console.log(n + ' passed');
