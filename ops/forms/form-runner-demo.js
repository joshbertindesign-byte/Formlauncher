/* form-runner-demo.js - sample data for trying form-runner.html without a cloud sign-in (open it with ?demo=1). Shipped in the release zip since 0.1.51 so the form editor's Preview has sample data on a real PC: with ?demo=1 the pages use ONLY this layer, never the cloud. Made-up data only. */
window.FpDemoLayer = function () {
  var entries = [], seq = 0, now = Date.now(), iso = function (d) { var p = function (n) { return String(n).padStart(2, '0'); }; return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate()) + 'T' + p(d.getHours()) + ':' + p(d.getMinutes()) + ':' + p(d.getSeconds()); };
  var need = function (pri, n, x) { return Object.assign({ line: 'Line 3', priority: pri, number: n, length: '12 ft', colour: 'White', cuts: 1 }, x || {}); };
  var docs = {
    schedule: { needs: [need(1, 'V816'), need(1, 'V819', { cuts: 2 }), need(2, 'V900', { colour: 'Black' }), Object.assign(need(1, 'V816'), { line: 'Line 1' })] },
    operators: { operators: { 1001: { name: 'Ann Operator', role: 'operator', dept: 'Production' }, 1002: { name: 'Bo Trainee', role: 'trainee', dept: 'Production' }, 9: { name: 'Sam Supervisor', role: 'supervisor', dept: 'QC' } } },
    'qc-hold': { racks: [{ serial: '601', number: '10010186', name: 'Sample jamb', length: '192"', colour: 'White', pieces: 140, since: '2026-11-19T09:12:00' }, { serial: '602', number: '10010192', name: 'Sample stile', length: '189"', colour: 'Black', pieces: 442, since: '2026-12-03T10:12:00' }, { serial: '603', number: '10010187', name: 'Sample sill', length: '213"', colour: 'White', pieces: 70, since: '2026-12-10T11:10:00' }] },
    config: { shifts: [{ name: 'Day', start: '06:00', end: '18:00' }, { name: 'Night', start: '18:00', end: '06:00' }], weightLimits: {}, nominals: {} },
    'profile-weights': { plants: { TX: { parts: { V816: { lbft: 0.03, min: 0.027, max: 0.033 }, V819: { lbft: 0.057, min: 0.05, max: 0.063 } } } } }
  };
  var rk = function (s, n, c, l, p, o) { return Object.assign({ serial: s, number: n, length: '12 ft', colour: c, line: l, pieces: p, counted: false, doomed: false, location: 'Floor', at: iso(new Date(now - 3600000 * (s % 7))) }, o || {}); };
  var feed = { generated: iso(new Date()), racks: [rk('501', 'V816', 'White', 'Line 3', 50, { counted: true, at: iso(new Date(now + 3600000)) }), rk('502', 'V819', 'Black', 'Line 3', 40), rk('503', 'V816', 'White', 'Line 1', 12), rk('504', 'V900', 'Black', 'Line 1', 30, { doomed: true, doomReason: 'Scratched' }), rk('505', 'V816', 'White', 'Line 3', 48), rk('506', 'V819', 'White', 'Line 3', 36), rk('507', 'V816', 'White', 'Line 1', 50), rk('508', 'V900', 'White', 'Line 3', 44), rk('509', 'V816', 'Black', 'Line 3', 50)] };
  // two open partial racks, so the partial list and the Shift sheet's "Parts left over" have something to show
  entries.push({ __s: 'shift', id: 'demo-p-1', t: 'partial', line: 'Line 3', number: 'V816', length: '12 ft', colour: 'White', pieces: 25, why: 'changeover', at: iso(new Date(now - 86400000 * 2)) }, { __s: 'shift', id: 'demo-p-2', t: 'partial', line: 'Line 1', number: 'V900', length: '12 ft', colour: 'Black', pieces: 40, why: 'the order changed', at: iso(new Date(now - 86400000)) });
  return {
    start: function () { }, pull: async function () { }, pullRacks: async function () { }, getDoc: async function (k) { return docs[k] || null; }, putDoc: async function (k, v) { docs[k] = JSON.parse(JSON.stringify(v)); return { skipped: false }; }, getFeed: async function () { return feed; },
    entries: async function (s) { return entries.filter(function (e) { return (e.__s || 'shift') === (s || 'shift'); }).map(function (e) { var o = Object.assign({}, e); delete o.__s; return o; }); },
    addEntry: async function (e, s) { var o = Object.assign({ id: 'd' + (++seq) }, e); entries.push(Object.assign({ __s: s || 'shift' }, o)); return o; },
    status: async function () { return { pending: 0, online: true, failed: 0 }; }
  };
};
