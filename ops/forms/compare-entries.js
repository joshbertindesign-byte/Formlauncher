// node ops/forms/compare-entries.js old.json new.json   - compares two lists of entries (old page vs staged runner) entry by entry.
// Ids made from the clock (shift and run ids) are replaced by placeholders first; at, term and id are ignored.
const fs = require('fs'); const [a, b] = process.argv.slice(2).map(f => JSON.parse(fs.readFileSync(f, 'utf8').replace(/^﻿/, '')));
const skip = new Set(['id', 'at', 'term', 'received_at', 'pending']);
function canon(list) { const map = {}; let n = 0; const sub = s => typeof s === 'string' ? s.replace(/[A-Z0-9-]+-[a-z0-9]{6,}(-p-[A-Za-z0-9|.\-]+|-\d+)?/g, m => { const base = m.match(/^[A-Z0-9-]+-[a-z0-9]{6,}/)[0]; if (!(base in map)) map[base] = 'S' + (++n); return m.replace(base, map[base]); }) : s;
  const walk = v => Array.isArray(v) ? v.map(walk) : (v && typeof v === 'object') ? Object.fromEntries(Object.entries(v).filter(([k]) => !skip.has(k)).map(([k, x]) => [k, walk(x)])) : sub(v); return list.map(walk); }
const A = canon(a), B = canon(b); let same = 0, diff = 0;
if (A.length !== B.length) console.log('different number of entries: old ' + A.length + ', new ' + B.length);
for (let i = 0; i < Math.max(A.length, B.length); i++) {
  const x = A[i] || {}, y = B[i] || {}, keys = new Set([...Object.keys(x), ...Object.keys(y)]), bad = [];
  keys.forEach(k => { if (JSON.stringify(x[k]) !== JSON.stringify(y[k])) bad.push(k + ': old ' + JSON.stringify(x[k]) + '  new ' + JSON.stringify(y[k])); });
  if (bad.length) { diff++; console.log('#' + (i + 1) + ' ' + (x.t || y.t) + (x.die ? ' die ' + x.die : '')); bad.forEach(m => console.log('    ' + m)); } else same++;
}
console.log(same + ' entries identical, ' + diff + ' differ'); process.exitCode = diff || A.length !== B.length ? 1 : 0;
