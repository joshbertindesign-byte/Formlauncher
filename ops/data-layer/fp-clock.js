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

  // ---- a tiny badge in the bottom-left corner so anyone can see which clock the page is using ----
  //   green dot  = the page runs on the SERVICE's clock (hover for the details)
  //   orange tag = "PC clock" (never synced), "PC clock off N min" (the page still uses site time) or "PC time zone differs"
  function badge() {
    try {
      if (!g.document || !g.document.body) return;
      try { if (g.parent && g.parent !== g && g.parent.FpClock) return; } catch (e) { }   // inside another FpClock page: the outer page shows it
      var s = status(), warn = '', title = '';
      var min = Math.round(Math.abs(s.skewMs) / 60000), sec = Math.round(s.skewMs / 1000);
      if (!s.synced) { warn = 'PC clock'; title = 'This page is using this PC\'s own clock: it has not reached the service for the time yet.'; }
      else if (s.tzMismatch) { warn = 'PC time zone differs'; title = 'Site time zone: ' + s.tz + '. This PC is set to ' + s.pcTz + '. Fix the PC\'s time zone.'; }
      else if (Math.abs(s.skewMs) > 120000) { warn = 'PC clock off ' + min + ' min'; title = 'This page uses the site (service) clock, so its times are right. This PC\'s own clock is ' + min + ' min ' + (s.skewMs > 0 ? 'behind' : 'ahead') + ': ask someone to fix it.'; }
      else { title = 'Site clock (from the service). This PC\'s own clock differs by ' + sec + ' s. Site time zone: ' + (s.tz || 'unknown') + '.'; }
      var el = g.document.getElementById('fp-clock-badge');
      if (!el) {
        el = g.document.createElement('div'); el.id = 'fp-clock-badge';
        el.style.cssText = 'position:fixed;left:6px;bottom:6px;z-index:2147483000;font:11px/1 Segoe UI,Arial,sans-serif;border-radius:9px;opacity:.8;color:#fff;cursor:default;user-select:none;max-width:60vw;white-space:nowrap;display:flex;align-items:center';
        var st = g.document.createElement('style'); st.textContent = '@media print{#fp-clock-badge{display:none!important}}'; el.appendChild(st);
        g.document.body.appendChild(el);
      }
      el.title = title; el.style.background = warn ? '#d9730d' : 'transparent'; el.style.padding = warn ? '3px 7px' : '0';
      var dot = el.querySelector('i'); if (!dot) { dot = g.document.createElement('i'); el.appendChild(dot); }
      dot.style.cssText = warn ? 'display:none' : 'display:block;width:8px;height:8px;border-radius:50%;background:#2e9d57;box-shadow:0 0 0 2px rgba(255,255,255,.6)';
      var tn = el.querySelector('b'); if (!tn) { tn = g.document.createElement('b'); tn.style.fontWeight = '600'; el.appendChild(tn); }
      tn.textContent = warn;
    } catch (e) { }
  }
  if (g.document && g.setInterval) { g.setInterval(badge, 4000); if (g.document.readyState === 'loading') g.document.addEventListener('DOMContentLoaded', badge); else badge(); }
  g.Date = new Proxy(RD, {
    construct: function (t, a, nt) { return a.length ? Reflect.construct(t, a, nt) : Reflect.construct(t, [now()], nt); },   // new Date() = site time; new Date(x) is unchanged
    apply: function () { return new RD(now()).toString(); },                                                                   // Date() as a function
    get: function (t, k) { return k === 'now' ? now : Reflect.get(t, k, t); }
  });
})(typeof window !== 'undefined' ? window : globalThis);
