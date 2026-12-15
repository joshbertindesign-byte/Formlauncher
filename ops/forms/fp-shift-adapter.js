/* fp-shift-adapter.js - feeds the staged-form engine with what the Shift sheet knows (needs, entries, people, rack feed, settings).
 * No screen, no network. It holds the Shift-sheet rules that are code on purpose (dies of a run, carry-over, weight limits, PIN check);
 * the form definition (shift-sheet.form.json) only NAMES them. Logic comes from fp-shift-pure.js (generated from the page).
 *   state = { line, needs, entries, feed, ledger, raw (weights), cust, cfg, ops (people), term }
 *   draft = { values, rows, carry:{key:'adopt'|'orphan'}, claims:{serial:true|false}, signoff:{id,name}|null, caseId }
 */
(function (root) {
  'use strict';
  var P = (typeof require === 'function' && typeof module !== 'undefined') ? require('./fp-shift-pure.js') : root.FpShiftPure;
  var NODATA = ['Idle / down', 'Start up', 'Scrapping'];

  function personOf(raw, state) {   // a scanned badge types FP + the ID; a typed ID has no prefix
    var s = String(raw == null ? '' : raw).trim(), id = s.replace(/^FP/, ''), o = (state.ops && state.ops.operators || {})[id];
    return o ? { raw: s, id: id, name: o.name, role: o.role || 'operator', dept: o.dept || '', pin: o.pin || null, label: o.name } : { raw: s, id: '', name: null, role: '', pin: null, label: s };
  }
  async function pinHash(salt, pin) {
    var s = salt + ':' + pin;
    if (typeof crypto !== 'undefined' && crypto.subtle && typeof TextEncoder !== 'undefined') { var b = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s)); return Array.from(new Uint8Array(b)).map(function (x) { return x.toString(16).padStart(2, '0'); }).join(''); }
    var h = 5381; for (var i = 0; i < s.length; i++) h = ((h * 33) ^ s.charCodeAt(i)) >>> 0; return 'x' + h.toString(16);
  }
  // who signs off: a supervisor's ID and PIN. Until a supervisor has a PIN, their ID alone signs off (owner decision, 8 Dec 2026).
  async function verifySignoff(state, idRaw, pin) {
    var sup = personOf(idRaw, state);
    if (!sup.id) return { ok: false, text: idRaw ? 'ID not found' : 'Scan the supervisor badge (or type the ID), then enter the PIN' };
    if (sup.role !== 'supervisor') return { ok: false, text: sup.name + ' is not a supervisor' };
    if (!sup.pin) return { ok: true, who: { id: sup.id, name: sup.name, dept: sup.dept || '' }, text: sup.name + ' (no PIN set yet: set one under Site setup, People)' };
    if (!pin) return { ok: false, text: sup.name + ': enter the PIN' };
    var ok = (await pinHash(sup.pin.s, String(pin))) === sup.pin.h;
    return ok ? { ok: true, who: { id: sup.id, name: sup.name, dept: sup.dept || '' }, text: sup.name + ' ✓' } : { ok: false, text: sup.name + ': wrong PIN' };
  }

  function ordersOf(state) { return P.runsOf(state.needs || [], state.line).map(function (r) { return { pri: r.pri, label: r.pri + ': ' + r.dies.map(function (d) { return d.number; }).join(' + '), dies: r.dies }; }); }
  function withNominal(dies, state) { return dies.map(function (d) { return Object.assign({}, d, { nom: (P.nominalFor(d, state.raw, state.cfg) || {}).lbft || null }); }); }
  function openOf(state) { return P.openShift(state.entries || [], state.line); }
  function runOf(state) { var sh = openOf(state); return sh ? P.currentRun(state.entries, sh.shiftId) : null; }

  // the weight check of the hourly stage: one message per weight outside the limits (none while a die is idle, starting up or scrapping)
  function makeHelpers(state) {
    return { weightIssues: function (scope) {
      var r = scope.row || {}, d = scope.item; if (!d || NODATA.indexOf(r.status) >= 0) return [];
      var out = []; (r.weights || []).forEach(function (w, i) { var m = P.weightIssue(d, w, state.raw, state.cfg); if (m) out.push('weight ' + (i + 1) + ' ' + m); }); return out;
    } };
  }

  // everything the engine's paths (ctx.*) and collections need for ONE stage
  function contextFor(stageId, state, draft) {
    draft = draft || {}; var v = draft.values || {}, now = P.isoLocal(new Date()), c = { now: now, term: state.term, key: state.line, collections: {}, signoff: draft.signoff || null };
    if (stageId === 'start') {
      var orders = ordersOf(state), order = orders.find(function (o) { return o.pri === (v.pri != null ? +v.pri : (orders[0] && orders[0].pri)); }) || orders[0], dies = order ? order.dies : [];
      var prev = P.pendingCarry(state.entries || [], state.line), plan = P.carryPlan(prev, dies), choice = draft.carry || {};
      var carry = [], orphans = [];
      plan.forEach(function (p) { var use = p.fits && (choice[p.key] || 'adopt') === 'adopt' ? 'adopt' : 'orphan'; carry.push({ key: p.key, die: p.die, pieces: p.pieces, use: use }); if (use === 'orphan') orphans.push({ key: p.key, number: p.number, length: p.length, colour: p.colour, pieces: p.pieces, why: p.fits ? 'operator did not take the parts left by the last shift' : 'the order changed' }); });
      // open partial racks of exactly a part of this order: adopted only when the operator says so; one left alone stays an open partial
      var gone = state.partialGone || {}, pp = P.partialPlan(P.openPartials(state.entries || []).filter(function (p) { return !gone[p.id]; }), dies);   // gone: removed from the list in the Partial racks check
      pp.forEach(function (p) { if (choice[p.key] === 'adopt') carry.push({ key: p.dieKey, die: p.die, pieces: p.pieces, use: 'adopt', partial: p.partial }); });
      plan = plan.concat(pp);
      c.caseId = draft.caseId || (state.term + '-' + Date.now().toString(36));
      c.pri = order ? order.pri : null; c.carryFrom = prev ? prev.shiftId : ''; c.carry = carry; c.plan = plan; c.diesWithNominal = withNominal(dies, state); c.trainee = !!(v.badge && v.badge.role === 'trainee');
      c.collections.dies = dies; c.collections.orders = orders; c.collections.orphans = orphans;
    } else {
      var sh = openOf(state), run = sh && P.currentRun(state.entries, sh.shiftId); if (!sh || !run) return c;
      c.caseId = sh.shiftId; c.runId = run.runId; c.collections.dies = run.dies;
      if (stageId === 'hourly') { var def = (state.cfg.shifts || P.DEFAULT_SHIFTS).find(function (s) { return s.name === sh.crew; }) || { name: sh.crew, start: '06:00', end: '18:00' }, hours = P.shiftLen(def) + 1; c.hours = hours; c.nowHour = P.hourIndex(sh.at, Date.now(), hours); c.shiftDef = def; }
      if (stageId === 'end' || stageId === 'changeover') c.made = P.madeSummary(P.allRacks(state.feed, state.ledger), run, P.ms(now));
      if (stageId === 'changeover') {
        var orders2 = ordersOf(state), nr = orders2.find(function (o) { return o.pri === (v.npri != null ? +v.npri : (orders2[0] && orders2[0].pri)); }) || orders2[0];
        c.collections.orders = orders2; c.newRunId = sh.shiftId + '-' + (state.entries.filter(function (e) { return e.t === 'run' && e.shiftId === sh.shiftId; }).length + 2);
        c.newDies = nr ? withNominal(nr.dies, state) : []; c.noCarry = [];
        c.newRunPri = nr ? nr.pri : null;
      }
      if (stageId === 'claim') {
        var handled = new Set(state.entries.filter(function (e) { return e.t === 'rack-claim' || (e.t === 'rack-dismiss' && e.line === sh.line); }).map(function (e) { return e.serial; })), keys = run.dies.map(function (d) { return d.key; });
        var un = ((state.feed && state.feed.racks) || []).filter(function (r) { return r.counted && !r.doomed && !handled.has(r.serial) && !r.line && P.ms(r.at) >= P.ms(run.at) && keys.indexOf(P.keyOf({ number: r.number, length: r.length, colour: r.colour })) >= 0; }).sort(function (a, b) { return P.ms(b.at) - P.ms(a.at); });
        var cl = draft.claims || {}; c.collections.unclaimed = un;
        c.collections.claimed = un.filter(function (r) { return cl[r.serial] === true; }); c.collections.dismissed = un.filter(function (r) { return cl[r.serial] === false; });
      }
    }
    return c;
  }
  var api = { personOf: personOf, verifySignoff: verifySignoff, pinHash: pinHash, ordersOf: ordersOf, openOf: openOf, runOf: runOf, makeHelpers: makeHelpers, contextFor: contextFor, NODATA: NODATA };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.FpShiftAdapter = api;
})(typeof window !== 'undefined' ? window : globalThis);
