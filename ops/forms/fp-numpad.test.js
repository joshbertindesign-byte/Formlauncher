// node ops/forms/fp-numpad.test.js - the pure part of the number pad (the drawing is checked in the browser pane)
const assert = require('assert'), N = require('./fp-numpad.js'); let n = 0; const t = (name, fn) => { try { fn(); n++; console.log('ok   ' + name); } catch (e) { console.log('FAIL ' + name + '\n     ' + e.message); process.exitCode = 1; } };
const press = (start, keys) => keys.reduce((v, k) => N.key(v, k), start);
t('digits append', () => assert.strictEqual(press('', ['0', '.', '0', '4', '0']), '0.040'));
t('a point on an empty box gives 0.', () => assert.strictEqual(press('', ['.', '5']), '0.5'));
t('only one point', () => assert.strictEqual(press('1', ['.', '2', '.', '3']), '1.23'));
t('back removes the last character, clear empties', () => { assert.strictEqual(press('0.04', ['back']), '0.0'); assert.strictEqual(press('812.5', ['clear']), ''); assert.strictEqual(press('', ['back']), ''); });
t('unknown keys change nothing', () => assert.strictEqual(press('12', ['next', 'done', 'x']), '12'));
t('layout is the old pad: 7 8 9 / 4 5 6 / 1 2 3 0', () => assert.deepStrictEqual(N.LAYOUT.map(r => r.slice(0, 4).join('')), ['789back', '456.', '1230']));
const type = (start, keys) => { let v = start, sh = N.autoShift(v); keys.forEach(k => { if (k === 'shift') { sh = !sh; return; } v = N.keyAbc(v, k, sh); sh = N.autoShift(v); }); return v; };
t('letters: first letter and the one after a full stop are capitals by themselves', () => assert.strictEqual(type('', ['b', 'o', 'w', '.', 'space', 'o', 'k']), 'Bow. Ok'));
t('letters: Shift is for one letter, and turns the automatic capital off', () => { assert.strictEqual(type('a', ['shift', 'b', 'c']), 'aBc'); assert.strictEqual(type('', ['shift', 'b']), 'b'); });
t('letters: one space at a time, none at the start; back and clear', () => { assert.strictEqual(type('', ['space', 'a', 'space', 'space', 'b']), 'A b'); assert.strictEqual(type('Ab', ['back']), 'A'); assert.strictEqual(type('Ab', ['clear']), ''); });
t('letters: digits and marks go in as they are', () => assert.strictEqual(type('x', ['8', '1', '8', '-', 'b', '/', ',']), 'x818-b/,'));
t('letters: every letter and digit has a key', () => { const all = [].concat.apply([], N.ABC); 'abcdefghijklmnopqrstuvwxyz0123456789'.split('').forEach(c => assert.ok(all.indexOf(c) >= 0, c)); });
console.log(n + ' passed');
