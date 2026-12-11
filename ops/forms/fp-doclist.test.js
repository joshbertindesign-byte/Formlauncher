// node ops/forms/fp-doclist.test.js
const assert = require('assert'), D = require('./fp-doclist.js');
let n = 0; const t = (name, fn) => Promise.resolve().then(fn).then(() => { n++; console.log('ok   ' + name); }, e => { console.log('FAIL ' + name + '\n     ' + e.stack.split('\n').slice(0, 3).join('\n     ')); process.exitCode = 1; });
const hooks = { hashPin: async p => ({ s: 'salt', h: 'H(' + p + ')' }) }, ctx = { now: '2026-12-11T10:00:00' };
const people = { id: 'people', shape: 'map', doc: 'operators', path: 'operators', keyField: 'id', fields: [
  { name: 'id', type: 'text', required: true }, { name: 'name', type: 'text', required: true }, { name: 'role', type: 'choice', options: ['operator', 'trainee', 'supervisor'], required: true },
  { name: 'pin', type: 'pin', onlyWhen: { field: 'role', eq: 'supervisor' } }] };
const shifts = { id: 'shifts', shape: 'array', path: 'shifts', minRows: 1, fields: [{ name: 'name', type: 'text', required: true }, { name: 'start', type: 'time', required: true }, { name: 'end', type: 'time', required: true }] };
const noms = { id: 'nom', shape: 'map', path: 'nominals', keyField: 'part', keyNorm: true, scalar: 'lbft', fields: [{ name: 'part', type: 'text', required: true }, { name: 'lbft', type: 'number', required: true }] };
const lims = { id: 'lim', shape: 'map', path: 'weightLimits', keyField: 'part', keyNorm: true, storeKey: true, pairMinMax: ['min', 'max'], fields: [{ name: 'part', type: 'text', required: true }, { name: 'min', type: 'number', store: 'string' }, { name: 'max', type: 'number', store: 'string' }] };
const lines = { id: 'lines', shape: 'set', path: 'activeLines', options: ['Line 1', 'Line 2', 'Line 3'] };
(async () => {
  const doc = { version: 1, saved: 'x', other: { keep: 1 }, operators: { '1001': { name: 'Ann', role: 'operator' }, '2000': { name: 'Sam', role: 'supervisor', pin: { s: 'a', h: 'b' } } } };
  await t('people: rows come from the document, sorted by ID', () => assert.deepStrictEqual(D.rows(people, doc).map(r => r.id), ['1001', '2000']));
  await t('people: saving unchanged rows reproduces the document (other keys kept, existing PIN kept)', async () => { const out = await D.apply(people, doc, D.rows(people, doc), ctx, hooks); assert.deepStrictEqual(out.operators, doc.operators); assert.deepStrictEqual(out.other, { keep: 1 }); assert.strictEqual(out.saved, ctx.now); });
  await t('people: a new PIN is scrambled, only for supervisors; the PIN text is never stored', async () => {
    const list = D.rows(people, doc); list[1].pinNew = '4321'; list.push({ id: 'FP3000', name: 'Bo', role: 'operator', pinNew: '9999' }); const out = await D.apply(people, doc, list, ctx, hooks);
    assert.deepStrictEqual(out.operators['2000'].pin, { s: 'salt', h: 'H(4321)' }); assert.deepStrictEqual(out.operators['3000'], { name: 'Bo', role: 'operator' }); assert.ok(!JSON.stringify(out).includes('"4321"'));
  });
  await t('people: removing a row removes the person', async () => { const out = await D.apply(people, doc, D.rows(people, doc).slice(0, 1), ctx, hooks); assert.deepStrictEqual(Object.keys(out.operators), ['1001']); });
  await t('people: checks (missing name, bad role, duplicate ID after FP prefix, short PIN)', () => {
    const errs = D.check(people, [{ id: '1', name: '', role: 'operator' }, { id: '2', name: 'x', role: 'boss' }, { id: '3', name: 'a', role: 'supervisor', pinNew: '12' }, { id: 'FP4', name: 'a', role: 'operator' }, { id: '4', name: 'b', role: 'operator' }]);
    const s = errs.join('|'); assert.ok(/name is needed/.test(s) && /not one of the choices/.test(s) && /4 to 8 digits/.test(s) && /appears twice/.test(s), s);
  });
  await t('shifts: array in order, at least one row', async () => {
    const d0 = { shifts: [{ name: 'Day', start: '06:00', end: '18:00' }] }, list = D.rows(shifts, d0); list.push({ name: 'Night', start: '18:00', end: '06:00' }); const out = await D.apply(shifts, d0, list, ctx, hooks);
    assert.deepStrictEqual(out.shifts.map(s => s.name), ['Day', 'Night']); assert.ok(D.check(shifts, []).length); assert.ok(D.check(shifts, [{ name: 'A', start: '6', end: '07:00' }]).join().includes('not a time'));
  });
  await t('nominals: key is the normalised part, value a plain number', async () => {
    const out = await D.apply(noms, { nominals: { old: 1 } }, [{ part: 'AB-12 x', lbft: '0.5' }, { part: 'blank', lbft: '' }], ctx, hooks); assert.deepStrictEqual(out.nominals, { ab12x: 0.5 });
    assert.deepStrictEqual(D.rows(noms, out), [{ part: 'ab12x', lbft: 0.5 }]);
  });
  await t('limits: min and max stay text like the old page, the part name is kept inside', async () => {
    const out = await D.apply(lims, {}, [{ part: 'AB-12', min: '0.4', max: '0.6' }, { part: 'CD', min: '', max: '1' }], ctx, hooks);
    assert.deepStrictEqual(out.weightLimits, { ab12: { part: 'AB-12', min: '0.4', max: '0.6' }, cd: { part: 'CD', min: '', max: '1' } }); assert.strictEqual(D.rows(lims, out)[0].part, 'AB-12');
    assert.ok(D.check(lims, [{ part: 'X', min: '5', max: '1' }]).join().includes('lowest value is above'));
  });
  await t('lines: all ticked means null (every line); otherwise the ticked list', async () => {
    let list = D.rows(lines, {}); assert.ok(list.every(r => r.on)); assert.strictEqual((await D.apply(lines, {}, list, ctx, hooks)).activeLines, null);
    list[1].on = false; const out = await D.apply(lines, {}, list, ctx, hooks); assert.deepStrictEqual(out.activeLines, ['Line 1', 'Line 3']); assert.deepStrictEqual(D.rows(lines, out).map(r => r.on), [true, false, true]);
  });
  console.log(n + ' passed');
})();
