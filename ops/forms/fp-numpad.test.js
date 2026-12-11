// node ops/forms/fp-numpad.test.js - the pure part of the number pad (the drawing is checked in the browser pane)
const assert = require('assert'), N = require('./fp-numpad.js'); let n = 0; const t = (name, fn) => { try { fn(); n++; console.log('ok   ' + name); } catch (e) { console.log('FAIL ' + name + '\n     ' + e.message); process.exitCode = 1; } };
const press = (start, keys) => keys.reduce((v, k) => N.key(v, k), start);
t('digits append', () => assert.strictEqual(press('', ['0', '.', '0', '4', '0']), '0.040'));
t('a point on an empty box gives 0.', () => assert.strictEqual(press('', ['.', '5']), '0.5'));
t('only one point', () => assert.strictEqual(press('1', ['.', '2', '.', '3']), '1.23'));
t('back removes the last character, clear empties', () => { assert.strictEqual(press('0.04', ['back']), '0.0'); assert.strictEqual(press('812.5', ['clear']), ''); assert.strictEqual(press('', ['back']), ''); });
t('unknown keys change nothing', () => assert.strictEqual(press('12', ['next', 'done', 'x']), '12'));
t('layout is the old pad: 7 8 9 / 4 5 6 / 1 2 3 0', () => assert.deepStrictEqual(N.LAYOUT.map(r => r.slice(0, 4).join('')), ['789back', '456.', '1230']));
console.log(n + ' passed');
