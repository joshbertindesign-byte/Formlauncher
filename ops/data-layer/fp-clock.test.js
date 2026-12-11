// node ops/data-layer/fp-clock.test.js   - run it under DIFFERENT process time zones (the test sets the site zone itself):
//   TZ=Asia/Tokyo node fp-clock.test.js     TZ=America/Los_Angeles node fp-clock.test.js     TZ=UTC node fp-clock.test.js
// Proves that "local" time in a page is the SITE's zone, whatever zone the PC is set to.
const NativeDate = Date;
require('./fp-clock.js');
const C = globalThis.FpClock; let pass = 0, fail = 0;
const ok = (c, m) => { if (c) pass++; else { fail++; console.log('FAIL: ' + m); } };
const eq = (a, b, m) => ok(a === b, m + '  (got ' + a + ', want ' + b + ')');
const ZONE = 'America/Chicago';

// before the service has answered: the page behaves like a normal page
ok(C.status().synced === false, 'starts unsynced');
{ const d = new Date(Date.UTC(2026, 11, 11, 16, 0, 0)); eq(d.getHours(), new NativeDate(Date.UTC(2026, 11, 11, 16, 0, 0)).getHours(), 'unsynced: local getters are the PC\'s own'); }

// the service answers: 2026-12-11 10:30:00 Chicago time = 16:30:00Z
C.set(NativeDate.UTC(2026, 11, 11, 16, 30, 0), undefined, ZONE);
ok(C.status().siteTime === true, 'site time on');
const T = (iso) => new NativeDate(iso).getTime();
const d = new Date(T('2026-12-11T16:30:00Z'));
eq(d.getHours(), 10, 'winter: 16:30Z is 10:30 in Chicago'); eq(d.getMinutes(), 30, 'minutes'); eq(d.getDate(), 11, 'date'); eq(d.getMonth(), 11, 'month'); eq(d.getFullYear(), 2026, 'year'); eq(d.getDay(), 5, 'Friday');
eq(d.getTimezoneOffset(), 360, 'winter offset is 360');
const s = new Date(T('2026-07-04T16:30:00Z')); eq(s.getHours(), 11, 'summer: 16:30Z is 11:30 CDT'); eq(s.getTimezoneOffset(), 300, 'summer offset 300');
// a shift that crosses midnight: 23:30 Chicago on the 11th is 05:30Z on the 12th; the site's day is still the 11th
const late = new Date(T('2026-12-12T05:30:00Z')); eq(late.getDate(), 11, 'late evening is still the 11th at the site'); eq(late.getHours(), 23, '23:00');
// constructors read the site's wall clock
eq(new Date(2026, 11, 11, 10, 30, 0).toISOString(), '2026-12-11T16:30:00.000Z', 'new Date(y,m,d,h,mi,s) = site wall clock (winter)');
eq(new Date(2026, 6, 4, 11, 30).toISOString(), '2026-07-04T16:30:00.000Z', 'new Date(y,m,d,h,mi) summer');
eq(new Date(2026, 11, 11).toISOString(), '2026-12-11T06:00:00.000Z', 'new Date(y,m,d) = site midnight');
eq(new Date('2026-12-11T10:30:00').toISOString(), '2026-12-11T16:30:00.000Z', 'a time with no zone is the site\'s wall clock');
eq(new Date('2026-12-11 10:30:00.250').getTime() % 1000, 250, 'milliseconds kept');
eq(Date.parse('2026-12-11T10:30:00'), T('2026-12-11T16:30:00Z'), 'Date.parse of a zone-less time');
eq(new Date('2026-12-11T10:30:00Z').toISOString(), '2026-12-11T10:30:00.000Z', 'a time WITH a zone is untouched');
eq(new Date('2026-12-11').toISOString(), '2026-12-11T00:00:00.000Z', 'a date alone is UTC, untouched');
eq(new Date(T('2026-12-11T16:30:00Z')).toISOString(), '2026-12-11T16:30:00.000Z', 'an epoch number is untouched');
// daylight saving turns over on the site's dates (2026: starts Mar 8 at 02:00, ends Nov 1 at 02:00)
eq(new Date(2026, 2, 8, 12, 0).toISOString(), '2026-03-08T17:00:00.000Z', 'noon on the DST start day is CDT');
eq(new Date(2026, 2, 7, 12, 0).toISOString(), '2026-03-07T18:00:00.000Z', 'noon the day before is CST');
eq(new Date(2026, 10, 1, 12, 0).toISOString(), '2026-11-01T18:00:00.000Z', 'noon on the DST end day is CST');
eq(new Date(2026, 10, 1, 1, 30).getHours(), 1, 'the repeated hour still reads 1');
// setters keep the site's wall clock across a DST change
{ const x = new Date(2026, 2, 7, 12, 0); x.setDate(8); eq(x.getHours(), 12, 'setDate across DST keeps noon'); eq(x.toISOString(), '2026-03-08T17:00:00.000Z', 'and the instant moved by 23 h'); }
{ const x = new Date(2026, 11, 11, 10, 30); x.setHours(23, 59, 0, 0); eq(x.toISOString(), '2026-12-12T05:59:00.000Z', 'setHours'); x.setDate(x.getDate() + 1); eq(x.getDate(), 12, 'setDate +1'); }
{ const x = new Date(2026, 0, 31, 9, 0); x.setMonth(1); eq(x.getMonth(), 2, 'setMonth overflow (Jan 31 -> Feb 31 -> Mar 3) like a normal Date'); eq(x.getDate(), 3, 'to the 3rd'); }
{ const x = new Date(2026, 11, 11, 10, 30); x.setMinutes(75); eq(x.getHours(), 11, 'setMinutes overflow'); eq(x.getMinutes(), 15, '15'); }
// monday-of-this-week arithmetic used by the pages
{ const n = new Date(T('2026-12-12T05:30:00Z')); const w = new Date(n); w.setDate(n.getDate() - ((n.getDay() + 6) % 7)); eq(w.getDate(), 7, 'Monday of that week is the 7th'); }
// text
eq(new Date(T('2026-12-12T05:30:00Z')).toDateString(), 'Fri Dec 11 2026', 'toDateString is the site\'s day');
eq(new Date(T('2026-12-11T16:30:00Z')).toTimeString().slice(0, 17), '10:30:00 GMT-0600', 'toTimeString');
eq(new Date(T('2026-12-11T16:30:00Z')).toLocaleTimeString('en-US'), '10:30:00 AM', 'toLocaleTimeString in the site zone');
eq(new Date(T('2026-12-11T16:30:00Z')).toLocaleDateString('en-US'), '12/11/2026', 'toLocaleDateString');
eq(new Date(T('2026-12-11T16:30:00Z')).toLocaleTimeString('en-US', { timeZone: 'UTC' }), '4:30:00 PM', 'an explicit zone wins');
ok(/^Fri Dec 11 2026 /.test(new Date(T('2026-12-11T16:30:00Z')).toString()), 'toString');
ok(new Date() instanceof Date && new Date() instanceof NativeDate, 'instanceof still works');
ok(typeof Date.now() === 'number' && Math.abs(Date.now() - T('2026-12-11T16:30:00Z')) < 5000, 'Date.now() is the service\'s clock (it stays near the time it gave)');
eq(Date.UTC(2026, 11, 11), NativeDate.UTC(2026, 11, 11), 'Date.UTC unchanged');
ok(isNaN(new Date('nonsense').getHours()), 'a bad date stays invalid');
// agreement with an independent calculation for many instants
{ const f = new Intl.DateTimeFormat('en-US', { timeZone: ZONE, hourCycle: 'h23', year: 'numeric', month: 'numeric', day: 'numeric', hour: 'numeric', minute: 'numeric', second: 'numeric' }); let bad = 0;
  for (let t = T('2026-01-01T00:00:00Z'); t < T('2027-01-01T00:00:00Z'); t += 37 * 60 * 1000 + 13000) { const p = {}; f.formatToParts(new NativeDate(t)).forEach(x => p[x.type] = +x.value); const q = new Date(t);
    if (q.getHours() !== p.hour % 24 || q.getDate() !== p.day || q.getMonth() !== p.month - 1 || q.getMinutes() !== p.minute) bad++;
    const back = new Date(q.getFullYear(), q.getMonth(), q.getDate(), q.getHours(), q.getMinutes(), q.getSeconds()).getTime(); if (back !== Math.floor(t / 1000) * 1000 && !(p.month === 11 && p.day === 1 && p.hour === 1)) bad++; }
  eq(bad, 0, 'a whole year of instants: fields match Intl, and the constructor reverses them (apart from the repeated DST hour)'); }
// a zone the engine does not know: nothing is changed
{ C.set(NativeDate.UTC(2026, 11, 11, 16, 30, 0), undefined, 'Not/AZone'); ok(C.status().siteTime === false, 'bad zone: site time off'); eq(new Date(2026, 11, 11, 10, 30).getHours(), 10, 'bad zone: normal constructor'); }
console.log((fail ? 'SOME FAILED' : 'ALL PASSED') + ' - ' + pass + ' passed, ' + fail + ' failed  (process TZ=' + (process.env.TZ || 'default') + ')');
process.exit(fail ? 1 : 0);
