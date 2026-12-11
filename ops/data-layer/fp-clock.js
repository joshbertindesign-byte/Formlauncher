/* fp-clock.js - the SITE clock. Load this FIRST in every page (before any other script).
 *
 * After it loads, time in the page is the SITE's time, never this PC's:
 *   - "now" (Date.now(), new Date()) is the service's clock. Between answers it runs on this PC's monotonic timer (performance.now),
 *     which does not move when somebody changes the PC's clock. The last known gap is remembered (localStorage) so a page that opens
 *     offline is still right.
 *   - "local time" is the SITE's time zone (from the service: sites.tz), not this PC's Windows time zone. getHours(), getDate(), getDay(),
 *     setHours(...), new Date(y, m, d, h), a time written without a zone ("2026-12-11T10:00:00"), toLocaleTimeString() and
 *     toDateString() all answer in the site's zone. So a shift ends, and a day turns over, at the right moment on every PC.
 *     toISOString(), getUTC*() and times with an explicit zone are not changed.
 *   - It makes no network call itself. fp-data.js asks the service (rpc fp_now) and hands the answer to FpClock.set().
 *   - A page that has never reached the service (and has nothing remembered) behaves like a normal page (this PC's clock and zone);
 *     FpClock.status().synced says false and the corner badge says so.
 * No plant data in this file.
 */
(function (g) {
  'use strict';
  if (g.FpClock) return;
  var RD = g.Date, P = RD.prototype, perf = g.performance, KEY = 'fp.clock';
  var off = 0, anchor = null, synced = false, tz = '', syncedAt = 0;
  try { var s0 = JSON.parse(g.localStorage.getItem(KEY) || 'null'); if (s0 && typeof s0.off === 'number' && isFinite(s0.off)) { off = s0.off; synced = true; tz = s0.tz || ''; syncedAt = s0.at || 0; } } catch (e) { }
  function mono() { return perf && perf.now ? perf.now() : 0; }
  function now() { return anchor ? anchor.server + (mono() - anchor.mono) : RD.now() + off; }

  // ---- the site's time zone: wall-clock fields of an instant, and the instant of wall-clock fields ----
  var fmts = {}, WD = { Sun: 0, Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6 };
  function fmt(z) {
    if (fmts[z] !== undefined) return fmts[z];
    try { fmts[z] = new Intl.DateTimeFormat('en-US', { timeZone: z, hourCycle: 'h23', year: 'numeric', month: 'numeric', day: 'numeric', hour: 'numeric', minute: 'numeric', second: 'numeric', weekday: 'short' }); }
    catch (e) { fmts[z] = null; }
    return fmts[z];
  }
  function siteOn() { return !!(synced && tz && fmt(tz)); }
  function fields(t) {   // t = epoch ms; returns the site's wall clock at that instant
    var o = {}, ps = fmt(tz).formatToParts(new RD(t)), i;
    for (i = 0; i < ps.length; i++) o[ps[i].type] = ps[i].value;
    return { y: +o.year, mo: +o.month - 1, d: +o.day, h: (+o.hour) % 24, mi: +o.minute, s: +o.second, dow: WD[o.weekday] };
  }
  function offsetAt(t) {   // ms to add to UTC to get the site's wall clock at instant t
    var f = fields(t), t0 = t - (((t % 1000) + 1000) % 1000);
    return Date_UTC(f.y, f.mo, f.d, f.h, f.mi, f.s) - t0;
  }
  var Date_UTC = RD.UTC;
  function instant(y, mo, d, h, mi, s, ms) {   // the instant when the site's wall clock reads these fields (fields may overflow, like the normal Date)
    var wall = Date_UTC(y, mo, d, h, mi, s, ms);
    if (!isFinite(wall)) return NaN;
    var t = wall - offsetAt(wall);
    return wall - offsetAt(t);
  }
  var ZONELESS = /^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,3})\d*)?)?$/;   // a date AND time with no zone: the site's wall clock
  function parseZoneless(str) {
    var m = ZONELESS.exec(String(str).trim()); if (!m) return null;
    return instant(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +(m[6] || 0), m[7] ? +(m[7] + '00').slice(0, 3) : 0);
  }
  function pad(n, w) { n = String(n); while (n.length < (w || 2)) n = '0' + n; return n; }
  var MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'], DAY = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  function gmtTag(t) { var m = Math.round(offsetAt(t) / 60000), sg = m < 0 ? '-' : '+'; m = Math.abs(m); return 'GMT' + sg + pad(Math.floor(m / 60)) + pad(m % 60); }

  var orig = {}, names;
  names = ['getFullYear', 'getMonth', 'getDate', 'getDay', 'getHours', 'getMinutes', 'getSeconds', 'getTimezoneOffset', 'setFullYear', 'setMonth', 'setDate', 'setHours', 'setMinutes', 'setSeconds', 'setMilliseconds', 'toString', 'toDateString', 'toTimeString', 'toLocaleString', 'toLocaleDateString', 'toLocaleTimeString'];
  names.forEach(function (n) { orig[n] = P[n]; });
  var getT = P.getTime, setT = P.setTime;
  function T(d) { return getT.call(d); }
  var GET = { getFullYear: 'y', getMonth: 'mo', getDate: 'd', getDay: 'dow', getHours: 'h', getMinutes: 'mi', getSeconds: 's' };
  Object.keys(GET).forEach(function (n) {
    var k = GET[n];
    P[n] = function () { if (!siteOn()) return orig[n].call(this); var t = T(this); return isNaN(t) ? NaN : fields(t)[k]; };
  });
  P.getTimezoneOffset = function () { if (!siteOn()) return orig.getTimezoneOffset.call(this); var t = T(this); return isNaN(t) ? NaN : -offsetAt(t) / 60000; };
  // setters: [first field, then the fields that may follow]
  var SET = { setFullYear: ['y', 'mo', 'd'], setMonth: ['mo', 'd'], setDate: ['d'], setHours: ['h', 'mi', 's', 'ms'], setMinutes: ['mi', 's', 'ms'], setSeconds: ['s', 'ms'], setMilliseconds: ['ms'] };
  Object.keys(SET).forEach(function (n) {
    var order = SET[n];
    P[n] = function () {
      if (!siteOn()) return orig[n].apply(this, arguments);
      var t = T(this); if (isNaN(t) && n !== 'setFullYear') return NaN;
      var f = isNaN(t) ? { y: 1970, mo: 0, d: 1, h: 0, mi: 0, s: 0 } : fields(t); f.ms = isNaN(t) ? 0 : ((t % 1000) + 1000) % 1000;
      for (var i = 0; i < order.length && i < arguments.length; i++) f[order[i]] = Number(arguments[i]);
      return setT.call(this, instant(f.y, f.mo, f.d, f.h, f.mi, f.s, f.ms));
    };
  });
  P.toDateString = function () { if (!siteOn()) return orig.toDateString.call(this); var t = T(this); if (isNaN(t)) return 'Invalid Date'; var f = fields(t); return DAY[f.dow] + ' ' + MON[f.mo] + ' ' + pad(f.d) + ' ' + pad(f.y, 4); };
  P.toTimeString = function () { if (!siteOn()) return orig.toTimeString.call(this); var t = T(this); if (isNaN(t)) return 'Invalid Date'; var f = fields(t); return pad(f.h) + ':' + pad(f.mi) + ':' + pad(f.s) + ' ' + gmtTag(t); };
  P.toString = function () { if (!siteOn()) return orig.toString.call(this); var t = T(this); if (isNaN(t)) return 'Invalid Date'; return P.toDateString.call(this) + ' ' + P.toTimeString.call(this); };
  ['toLocaleString', 'toLocaleDateString', 'toLocaleTimeString'].forEach(function (n) {
    P[n] = function (loc, opts) { if (!siteOn() || (opts && opts.timeZone)) return orig[n].call(this, loc, opts); return orig[n].call(this, loc, Object.assign({}, opts || {}, { timeZone: tz })); };
  });

  // serverMs = the service's clock at the moment it answered; midMono = this PC's timer halfway through the request
  function set(serverMs, midMono, zone) {
    if (typeof serverMs !== 'number' || !isFinite(serverMs)) return false;
    var m = typeof midMono === 'number' ? midMono : mono();
    anchor = { server: serverMs, mono: m };
    off = serverMs - (RD.now() - (mono() - m)); synced = true; if (zone) tz = String(zone); syncedAt = serverMs;
    try { g.localStorage.setItem(KEY, JSON.stringify({ off: off, tz: tz, at: serverMs })); } catch (e) { }
    return true;
  }
  function status() { return { synced: synced, tz: tz, siteTime: siteOn(), syncedAt: syncedAt }; }
  g.FpClock = { now: now, set: set, status: status, mono: mono };

  // ---- a tiny badge in the bottom-left corner: a green dot while the page runs on SITE time, an orange tag when it cannot ----
  function badge() {
    try {
      if (!g.document || !g.document.body) return;
      try { if (g.parent && g.parent !== g && g.parent.FpClock) return; } catch (e) { }   // inside another FpClock page: the outer page shows it
      var st = status(), warn = '', title = '';
      if (!st.synced) { warn = 'PC clock'; title = 'This page is using this PC\'s own clock and time zone: it has not reached the service for the site time yet.'; }
      else if (!st.siteTime) { warn = 'Site zone unknown'; title = 'The service did not give a time zone, so this page shows this PC\'s zone (the moment itself is the service\'s).'; }
      else { title = 'Site time, from the service (' + st.tz + '). This PC\'s own clock and time zone are not used.'; }
      var el = g.document.getElementById('fp-clock-badge');
      if (!el) {
        el = g.document.createElement('div'); el.id = 'fp-clock-badge';
        el.style.cssText = 'position:fixed;left:6px;bottom:6px;z-index:2147483000;font:11px/1 Segoe UI,Arial,sans-serif;border-radius:9px;opacity:.8;color:#fff;cursor:default;user-select:none;max-width:60vw;white-space:nowrap;display:flex;align-items:center';
        var sty = g.document.createElement('style'); sty.textContent = '@media print{#fp-clock-badge{display:none!important}}'; el.appendChild(sty);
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

  function isNum(x) { return typeof x === 'number' || (typeof x === 'object' && x !== null && typeof x.valueOf() === 'number'); }
  g.Date = new Proxy(RD, {
    construct: function (t, a, nt) {
      if (!a.length) return Reflect.construct(t, [now()], nt);   // new Date() = site time
      if (siteOn()) {
        if (a.length === 1 && typeof a[0] === 'string') { var z = parseZoneless(a[0]); if (z !== null) return Reflect.construct(t, [z], nt); }
        if (a.length >= 2 && a.every(isNum)) {   // new Date(y, m, d, h, mi, s, ms): the site's wall clock
          var y = Number(a[0]); if (y >= 0 && y <= 99) y += 1900;
          return Reflect.construct(t, [instant(y, Number(a[1]), a.length > 2 ? Number(a[2]) : 1, a.length > 3 ? Number(a[3]) : 0, a.length > 4 ? Number(a[4]) : 0, a.length > 5 ? Number(a[5]) : 0, a.length > 6 ? Number(a[6]) : 0)], nt);
        }
      }
      return Reflect.construct(t, a, nt);
    },
    apply: function () { return new RD(now()).toString(); },   // Date() as a function
    get: function (t, k) {
      if (k === 'now') return now;
      if (k === 'parse') return function (s) { if (siteOn() && typeof s === 'string') { var z = parseZoneless(s); if (z !== null) return z; } return RD.parse(s); };
      return Reflect.get(t, k, t);
    }
  });
})(typeof window !== 'undefined' ? window : globalThis);
