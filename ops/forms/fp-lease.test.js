// node fp-lease.test.js   the pure part of the badge-in lease
const assert = require('assert'), L = require('./fp-lease.js'); let n = 0; const t = (name, f) => { f(); n++; };
const ann = { id: '1001', name: 'Ann', role: 'operator', dept: 'Production' }, bo = { id: '1002', name: 'Bo', role: 'supervisor', dept: 'QC' }, I = 180000;
t('a badge starts a lease; nothing else does', () => {
  let s = L.next(null, { type: 'touch' }, 0, I); assert.strictEqual(s.person, null);
  s = L.next(s, { type: 'badge', person: { id: '', name: null } }, 0, I); assert.strictEqual(s.person, null, 'an unknown ID holds nothing');
  s = L.next(s, { type: 'badge', person: ann }, 1000, I); assert.deepStrictEqual([s.person.id, s.until], ['1001', 181000]);
});
t('activity renews it; idle time ends it; a touch after the end does not bring it back', () => {
  let s = L.next(null, { type: 'badge', person: ann }, 0, I); s = L.next(s, { type: 'touch' }, 100000, I); assert.strictEqual(s.until, 280000);
  s = L.next(s, { type: 'tick' }, 279999, I); assert.strictEqual(s.person.id, '1001'); s = L.next(s, { type: 'touch' }, 280000, I); assert.strictEqual(s.person, null);
});
t('Done ends it at once; the next badge is the next person', () => {
  let s = L.next(null, { type: 'badge', person: ann }, 0, I); s = L.next(s, { type: 'done' }, 5, I); assert.strictEqual(s.person, null);
  s = L.next(s, { type: 'badge', person: bo }, 10, I); assert.strictEqual(s.person.id, '1002');
});
t('what an entry records: person, department, level', () => { assert.deepStrictEqual(L.by(bo), { id: '1002', name: 'Bo', dept: 'QC', level: 'supervisor' }); assert.strictEqual(L.by(null), null); });
console.log(n + ' passed');
