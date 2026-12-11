/* fp-clock.js - the SITE clock. Load this FIRST in every page (before any other script).
 *
 * After it loads, "now" in the page (Date.now(), new Date()) is the SERVICE's clock, not this PC's clock, so every terminal,
 * screen and report in the plant agrees on the time, the shift and the day even when a PC's own clock drifts.
 *   - It makes no network call itself. fp-data.js asks the service (rpc fp_now) and hands the answer to FpClock.set().
 *   - Between answers the time runs on this PC's monotonic timer (performance.now), which does not move when somebody changes the PC's clock.
 *   - The last known gap is remembered (localStorage), so a page that opens offline is still right. A PC that has never reached the
 *     service keeps its own clock, and FpClock.status().synced says false (the data layer reports it in the heartbeat).
 *   - The time ZONE comes from the service too (status().tz). Dates are still shown in this PC's zone; status().tzMismatch is true when
 *     the PC is set to a different zone than the site, so a wrongly configured PC can be found.
 * No plant data in this file.
 */
(function (g) {
  'use strict';
  if (g.FpClock) return;
  var RD = g.Date, perf = g.performance, KEY = 'fp.clock';
  var off = 0, anchor = null, synced = false, tz = '', syncedAt = 0;
  try { var s = JSON.parse(g.localStorage.getItem(KEY) || 'null'); if (s && typeof s.off === 'number' && isFinite(s.off)) { off = s.off; synced = true; tz = s.tz || ''; syncedAt = s.at || 0; } } catch (e) { }
  function mono() { return perf && perf.now ? perf.now() : 0; }
  function now() { return anchor ? anchor.server + (mono() - anchor.mono) : RD.now() + off; }
  // serverMs = the service's clock at the moment it answered; midMono = this PC's timer halfway through the request
  function set(serverMs, midMono, zone) {
    if (typeof serverMs !== 'number' || !isFinite(serverMs)) return false;
    var m = typeof midMono === 'number' ? midMono : mono();
    anchor = { server: serverMs, mono: m };
    off = serverMs - (RD.now() - (mono() - m)); synced = true; if (zone) tz = String(zone); syncedAt = serverMs;
    try { g.localStorage.setItem(KEY, JSON.stringify({ off: off, tz: tz, at: serverMs })); } catch (e) { }
    return true;
  }
  function pcTz() { try { return Intl.DateTimeFormat().resolvedOptions().timeZone || ''; } catch (e) { return ''; } }
  function status() {
    var p = pcTz();
    return { synced: synced, skewMs: Math.round(now() - RD.now()), tz: tz, pcTz: p, tzMismatch: !!(tz && p && tz !== p), syncedAt: syncedAt };
  }
  g.FpClock = { now: now, set: set, status: status, mono: mono };
  g.Date = new Proxy(RD, {
    construct: function (t, a, nt) { return a.length ? Reflect.construct(t, a, nt) : Reflect.construct(t, [now()], nt); },   // new Date() = site time; new Date(x) is unchanged
    apply: function () { return new RD(now()).toString(); },                                                                   // Date() as a function
    get: function (t, k) { return k === 'now' ? now : Reflect.get(t, k, t); }
  });
})(typeof window !== 'undefined' ? window : globalThis);
