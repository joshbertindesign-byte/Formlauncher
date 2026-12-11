// node ops/forms/replay.js <file.jsonl> [more files...]
// Replays RECORDED shift entries (written by the old Shift sheet) through the staged-form engine: from each recorded entry it rebuilds what the person
// typed, lets the engine build the entry again, and compares. Differences are listed by field name. Real data stays outside the repository; this prints
// counts and field names only, never values from the files.
const fs = require('fs'), S = require('./fp-staged.js'), A = require('./fp-shift-adapter.js'), def = require('./shift-sheet.form.json');
const stage = id => def.stages.find(s => s.id === id), skip = new Set(['id', 'term', 'at', 'received_at']);
const files = process.argv.slice(2); if (!files.length) { console.error('usage: node replay.js file.jsonl ...'); process.exit(2); }
const entries = []; files.forEach(f => fs.readFileSync(f, 'utf8').replace(/^\uFEFF/, '').split(/\r?\n/).forEach(l => { l = l.trim(); if (l) { try { entries.push(JSON.parse(l)); } catch (_) { } } }));
const ok = {}, diffs = {}, tally = (k, good, detail) => { (ok[k] = ok[k] || [0, 0])[good ? 0 : 1]++; if (!good) (diffs[k] = diffs[k] || {})[detail] = (diffs[k][detail] || 0) + 1; };
const norm = o => JSON.parse(JSON.stringify(o, (k, v) => v === undefined ? null : v));
function compare(kind, got, want) {
  const g = norm(got), w = norm(want), fields = new Set([...Object.keys(g), ...Object.keys(w)].filter(k => !skip.has(k))), bad = [];
  fields.forEach(k => { if (JSON.stringify(g[k]) !== JSON.stringify(w[k])) bad.push(k + (k in g ? (k in w ? ' (value/type differs)' : ' (extra in new)') : ' (missing in new)')); });
  if (!bad.length) tally(kind, true); else bad.forEach(b => tally(kind, false, b));
}
const personOf = (e) => ({ raw: e.operatorId, id: e.operatorId, name: e.operatorName, role: e.trainee ? 'trainee' : 'operator', label: e.operatorName });
const helpers = { weightIssues: () => [] };   // discrepancies were computed from the plant weights sheet at the time; the recorded ones are replayed instead (below)
const runOf = {};   // runId -> dies (from the recorded start / run entries)
entries.filter(e => e.t === 'shift-start' || e.t === 'run').forEach(e => { runOf[e.runId] = e.dies; });
entries.forEach(e => {
  try {
    if (e.t === 'shift-start') {
      const ctx = { now: e.at, term: e.term, key: e.line, caseId: e.shiftId, pri: e.pri, carryFrom: e.carryFrom, carry: e.carry, diesWithNominal: e.dies, trainee: e.trainee, collections: { dies: e.dies, orphans: [] } };
      const out = S.build(def, stage('start'), { values: { crew: e.crew, pri: e.pri, badge: personOf(e), cal: e.caliperOn }, ctx }, helpers);
      compare('shift-start', Object.assign(out[0], { term: e.term }), e);
    } else if (e.t === 'hourly') {
      const dies = runOf[e.runId]; if (!dies) return tally('hourly', false, 'no start entry for this run in the files');
      const rows = {}; rows[e.die] = { status: e.status, color: e.color, length: e.length, gauge: e.gauge, speed: e.speed || '', weights: e.weights };
      dies.forEach(d => { if (!rows[d.letter]) rows[d.letter] = { status: 'Idle / down', weights: Array(d.cuts || 1).fill('') }; });
      const h = { weightIssues: (scope) => (scope.item.letter === e.die ? (e.discrepancy || []).filter(m => /^weight/.test(m)) : []) };
      const ctx = { now: e.at, term: e.term, key: e.line || '', runId: e.runId, collections: { dies }, signoff: e.sup || null };
      const out = S.build(def, stage('hourly'), { values: { hour: e.hour }, rows: { dies: rows }, ctx, case: { shiftId: e.shiftId } }, h), mine = out.find(x => x.die === e.die);
      if (!('speed' in e)) delete mine.speed;   // entries written before the speed field existed
      mine.discrepancy = mine.discrepancy.map(m => m); compare('hourly', mine, e);
    } else if (e.t === 'shift-end') {
      const dies = (e.endCounts || []).map(c => ({ letter: c.die, key: c.key, number: c.number, length: c.length, colour: c.colour }));
      const rows = {}; (e.endCounts || []).forEach(c => { rows[c.die] = { pieces: c.pieces }; });
      const ctx = { now: e.at, term: e.term, key: e.line, collections: { dies }, made: [] }, hand = e.handoverTo ? { raw: e.handoverTo, label: e.handoverTo } : null;
      const out = S.build(def, stage('end'), { values: { mhe: e.machineEnd, cale: e.caliperOff, hand }, rows: { dies: rows }, ctx, case: { shiftId: e.shiftId } }, helpers);
      const want = Object.assign({}, e), got = out.find(x => x.t === 'shift-end'); if (!hand) got.handoverTo = ''; compare('shift-end', got, want);
    }
  } catch (err) { tally(e.t, false, 'engine error: ' + err.message); }
});
const kinds = Object.keys(ok); if (!kinds.length) console.log('no shift-start / hourly / shift-end entries found');
kinds.forEach(k => console.log(k.padEnd(12) + ' same: ' + ok[k][0] + '  differ: ' + ok[k][1] + (diffs[k] ? '  -> ' + Object.entries(diffs[k]).map(([f, n]) => f + ' x' + n).join('; ') : '')));
const other = {}; entries.forEach(e => { if (!['shift-start', 'hourly', 'shift-end'].includes(e.t)) other[e.t] = (other[e.t] || 0) + 1; });
if (Object.keys(other).length) console.log('not replayed (no input to rebuild from): ' + Object.entries(other).map(([t, n]) => t + ' x' + n).join(', '));
process.exitCode = kinds.some(k => ok[k][1]) ? 1 : 0;
