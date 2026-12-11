/* form-runner-demo.js - sample data for trying form-runner.html without a cloud sign-in (open it with ?demo=1). NOT shipped in the release zip. Made-up data only. */
window.FpDemoLayer = function () {
  var entries = [], seq = 0, now = Date.now(), iso = function (d) { var p = function (n) { return String(n).padStart(2, '0'); }; return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate()) + 'T' + p(d.getHours()) + ':' + p(d.getMinutes()) + ':' + p(d.getSeconds()); };
  var need = function (pri, n, x) { return Object.assign({ line: 'Line 3', priority: pri, number: n, length: '12 ft', colour: 'White', cuts: 1 }, x || {}); };
  var docs = {
    schedule: { needs: [need(1, 'V816'), need(1, 'V819', { cuts: 2 }), need(2, 'V900', { colour: 'Black' }), Object.assign(need(1, 'V816'), { line: 'Line 1' })] },
    operators: { operators: { 1001: { name: 'Ann Operator', role: 'operator' }, 1002: { name: 'Bo Trainee', role: 'trainee' }, 9: { name: 'Sam Supervisor', role: 'supervisor' } } },
    config: { shifts: [{ name: 'Day', start: '06:00', end: '18:00' }, { name: 'Night', start: '18:00', end: '06:00' }], weightLimits: {}, nominals: {} },
    'profile-weights': { plants: { TX: { parts: { V816: { lbft: 0.03, min: 0.027, max: 0.033 }, V819: { lbft: 0.057, min: 0.05, max: 0.063 } } } } }
  };
  var feed = { generated: iso(new Date()), racks: [{ serial: '501', number: 'V816', length: '12 ft', colour: 'White', counted: true, pieces: 50, at: iso(new Date(now + 3600000)) }] };
  return {
    start: function () { }, pull: async function () { }, pullRacks: async function () { }, getDoc: async function (k) { return docs[k] || null; }, putDoc: async function (k, v) { docs[k] = JSON.parse(JSON.stringify(v)); return { skipped: false }; }, getFeed: async function () { return feed; },
    entries: async function () { return entries.map(function (e) { return e; }); },
    addEntry: async function (e) { var o = Object.assign({ id: 'd' + (++seq) }, e); entries.push(o); return o; },
    status: async function () { return { pending: 0, online: true, failed: 0 }; }
  };
};
