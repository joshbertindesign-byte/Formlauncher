// Runs fp-data.js against a pretend Supabase server (in memory). No network, no real project.  node fp-data.test.js
const FpData = require('./fp-data.js');
let fails = 0; const ok = (c, t) => { console.log((c ? 'OK   ' : 'FAIL ') + t); if (!c) fails++; };

function fakeServer() {
  const s = { entries: [], docs: {}, hb: {}, racks: {}, tokens: new Set(), down: false, calls: 0, badKind: 'bad', forbidKind: 'forbidden', now: () => new Date().toISOString(), tick: 0 };
  s.fetch = async (u, o) => {
    s.calls++; if (s.down) throw new TypeError('network down');
    const url = new URL(u), p = url.pathname, q = url.searchParams, m = o.method, body = o.body ? JSON.parse(o.body) : null, auth = (o.headers.Authorization || '').replace('Bearer ', '');
    const R = (status, data) => ({ status, text: async () => (data === undefined ? '' : JSON.stringify(data)) });
    if (p === '/auth/v1/token') { const t = 'tok' + (++s.tick); s.tokens.add(t); return R(200, { access_token: t, expires_in: 3600, refresh_token: 'ref' + s.tick }); }
    if (!s.tokens.has(auth)) return R(401, { message: 'bad token' });
    if (p === '/rest/v1/entries' && m === 'POST') {
      if (body.some(r => r.kind === s.forbidKind)) return R(403, { message: 'row-level security' });
      if (body.some(r => r.kind === s.badKind)) return R(400, { message: 'bad row' });
      const at = s.now() + String(++s.tick).padStart(3, '0'); for (const r of body) if (!s.entries.some(e => e.id === r.id)) s.entries.push(Object.assign({}, r, { received_at: new Date(Date.now() + s.tick).toISOString() })); return R(201);
    }
    if (p === '/rest/v1/entries' && m === 'GET' && q.get('id')) { const id = q.get('id').replace('eq.', ''), st1 = q.get('stream').replace('eq.', ''); return R(200, s.entries.filter(e => e.id === id && e.stream === st1).map(e => ({ id: e.id, at: e.at, payload: e.payload }))); }
    if (p === '/rest/v1/entries' && m === 'GET') {
      const st = q.get('stream').replace('eq.', ''), gte = q.get('received_at').replace('gte.', ''), lim = +q.get('limit');
      return R(200, s.entries.filter(e => e.stream === st && e.received_at >= gte).sort((a, b) => a.received_at < b.received_at ? -1 : a.received_at > b.received_at ? 1 : a.id < b.id ? -1 : 1).slice(0, lim).map(e => ({ id: e.id, at: e.at, payload: e.payload, received_at: e.received_at })));
    }
    if (p === '/rest/v1/documents' && m === 'GET' && q.get('updated_at')) { const k = q.get('key').replace('eq.', ''), gt = (q.get('updated_at') || '').replace('gt.', ''), d = s.docs[k]; return R(200, d && (!gt || d.updated_at > gt) ? [{ value: d.value, updated_at: d.updated_at }] : []); }
    if (p === '/rest/v1/documents' && m === 'GET' && !q.get('updated_at')) { const k = q.get('key').replace('eq.', ''), d = s.docs[k]; if (s.onDocRead) { const f = s.onDocRead; s.onDocRead = null; f(k); } return R(200, d ? [{ value: d.value, updated_at: d.updated_at }] : []); }
    if (p === '/rest/v1/documents' && m === 'PATCH') { const k = q.get('key').replace('eq.', ''), eq = q.get('updated_at').replace('eq.', ''), d = s.docs[k]; if (!d || d.updated_at !== eq) return R(200, []); s.docs[k] = { value: body.value, updated_at: new Date(Date.now() + (++s.tick)).toISOString() }; return R(200, [{ key: k }]); }
    if (p === '/rest/v1/documents' && m === 'POST' && /ignore-duplicates/.test(o.headers.Prefer || '')) { if (s.docs[body.key]) return R(200, []); s.docs[body.key] = { value: body.value, updated_at: new Date(Date.now() + (++s.tick)).toISOString() }; return R(201, [{ key: body.key }]); }
    if (p === '/rest/v1/documents' && m === 'POST') { s.docs[body.key] = { value: body.value, updated_at: new Date(Date.now() + (++s.tick)).toISOString() }; return R(201); }
    if (p === '/rest/v1/racks' && m === 'GET') { const u = q.get('updated_at') || '', ser = q.get('serial'); let rows = Object.values(s.racks); if (u.startsWith('gt.')) rows = rows.filter(r => r.updated_at > u.slice(3)); if (ser) { const ids = ser.slice(4, -1).split(','); rows = rows.filter(r => ids.includes(r.serial)); } rows = rows.sort((a, b) => a.updated_at < b.updated_at ? -1 : 1).slice(0, +(q.get('limit') || 1000)); if (q.get('select') === 'serial,updated_at') rows = rows.map(r => ({ serial: r.serial, updated_at: r.updated_at })); return R(200, rows); }
    if (p === '/rest/v1/heartbeats' && m === 'POST') { s.hb[body.term] = body; return R(201); }
    return R(404, { message: 'no such thing ' + p });
  };
  return s;
}
const dev = (srv, term) => FpData.create({ config: { url: 'https://x.test', key: 'k', email: term + '@d', password: 'p', term }, store: FpData.memoryStore(), fetch: srv.fetch, version: 'test' });

(async () => {
  // 1 offline: the entry is safe on disk, readable, and waits
  let srv = fakeServer(), A = dev(srv, 'T1'); srv.down = true;
  const e1 = await A.addEntry({ t: 'shift-start', line: 'L1', shiftId: 'S1', at: '2026-12-09T08:00:00' });
  await A.flush(); let st = await A.status();
  ok(st.pending === 1 && !st.online, 'offline: entry waits in the outbox (pending=' + st.pending + ', online=' + st.online + ')');
  ok((await A.entries('shift')).length === 1 && (await A.entries('shift'))[0].shiftId === 'S1', 'offline: the page can still read its own entry from the local copy');
  // 2 back online: sent once; same id twice is still one row
  srv.down = false; let f = await A.flush(); st = await A.status();
  ok(f.sent === 1 && st.pending === 0 && srv.entries.length === 1, 'back online: sent=' + f.sent + ', pending=' + st.pending + ', server rows=' + srv.entries.length);
  await A.addEntry(Object.assign({}, e1)); await A.flush();   // same id again
  ok(srv.entries.length === 1, 'same entry id sent again: server still has ' + srv.entries.length + ' row');
  ok(!(await A.entries('shift'))[0].pending, 'sent entry is no longer marked pending');
  // 3 the time is stored with its zone (local time with no zone is read as this PC's time)
  ok(/Z$/.test(srv.entries[0].at), 'server time has a zone: ' + srv.entries[0].at);
  ok(srv.entries[0].payload.at === '2026-12-09T08:00:00', 'payload keeps the entry exactly as the page wrote it');
  // 4 second device pulls it; pulling again fetches nothing new and is small
  const B = dev(srv, 'T2'); const n1 = await B.pull('shift'); const b1 = B.meterReport().total.recv; const n2 = await B.pull('shift'); const b2 = B.meterReport().total.recv - b1;
  ok(n1 === 1 && (await B.entries('shift')).length === 1, 'second device pulled ' + n1 + ' new entry');
  ok(n2 === 0, 'second pull finds nothing new (' + n2 + ')');
  // 5 ordering of entries written in the same second
  for (let i = 0; i < 3; i++) await A.addEntry({ t: 'hourly', n: i, shiftId: 'S1', at: '2026-12-09T09:00:00' }); await A.flush();
  const order = (await A.entries('shift')).filter(x => x.t === 'hourly').map(x => x.n).join('');
  ok(order === '012', 'same-second entries keep the order they were written (' + order + ')');
  // 6 one bad row does not hold the others back
  await A.addEntry({ t: 'hourly', n: 7, at: '2026-12-09T10:00:00' }); await A.addEntry({ t: 'bad', at: '2026-12-09T10:00:01' }); await A.addEntry({ t: 'hourly', n: 8, at: '2026-12-09T10:00:02' });
  srv.badKind = 'bad'; await A.flush(); st = await A.status();
  ok(st.pending === 0 && st.failed === 1 && srv.entries.filter(e => e.kind === 'hourly').length === 5, 'bad row isolated: pending=' + st.pending + ', failed=' + st.failed + ', good rows on server=' + srv.entries.filter(e => e.kind === 'hourly').length);
  // 7 a refused token signs in again by itself
  srv.tokens.clear(); await A.addEntry({ t: 'hourly', n: 9, at: '2026-12-09T11:00:00' }); await A.flush(); st = await A.status();
  ok(st.pending === 0 && srv.entries.some(e => e.payload.n === 9), 'expired token: signed in again and sent');
  // 8 documents: first read fetches, unchanged read costs almost nothing, a change is fetched, put skips unchanged
  srv.docs.schedule = { value: { needs: [{ line: 'L1' }] }, updated_at: '2026-12-09T07:00:00.000Z' };
  let d = await B.getDoc('schedule'); let r0 = B.meterReport().kinds.documents.recv;
  ok(d && d.needs.length === 1, 'document fetched the first time');
  d = await B.getDoc('schedule'); const unchanged = B.meterReport().kinds.documents.recv - r0;
  ok(unchanged <= 3 && d.needs.length === 1, 'unchanged document: ' + unchanged + ' bytes received, still returned from the local copy');
  srv.docs.schedule = { value: { needs: [{ line: 'L1' }, { line: 'L2' }] }, updated_at: '2026-12-09T08:30:00.000Z' };
  d = await B.getDoc('schedule'); ok(d.needs.length === 2, 'changed document is fetched again');
  srv.down = true; d = await B.getDoc('schedule'); ok(d && d.needs.length === 2, 'offline: the last copy is returned'); srv.down = false;
  const H = dev(srv, 'HOST'); const w1 = await H.putDoc('erp-feed', { racks: [1, 2] }); const calls = srv.calls; const w2 = await H.putDoc('erp-feed', { racks: [1, 2] });
  ok(!w1.skipped && w2.skipped && srv.calls === calls, 'writing an unchanged document is skipped without calling the server');
  // 9 heartbeat only when something changed
  const h1 = await A.heartbeat(); const h2 = await A.heartbeat();
  ok(!h1.skipped && h2.skipped && srv.hb.t1 && srv.hb.t1.status.meter.total.calls > 0, 'heartbeat sent once, second skipped; carries the byte totals');
  // 10 meter
  const mr = A.meterReport(); ok(mr.total.sent > 0 && mr.total.recv > 0 && mr.kinds.entries, 'bytes are counted by kind: ' + Object.keys(mr.kinds).join(', ') + ' (sent ' + mr.total.sent + ', received ' + mr.total.recv + ')');
  // 11 racks: the first pull gets all, later pulls only the changed rows; empty fields come back the way the pages expect
  const hostRack = (n, extra) => Object.assign({ serial: String(n), number: '817', length: '212"', colour: 'White', pieces: 140, at: '2026-12-09T11:26:59', location: 'Finished Goods', tab: 'fg', counted: true, doomed: false, doom_reason: null, line: null, ws: null, ws_status: null, reprint_of: null, reprint_state: null, scanned: null, updated_at: new Date(Date.now() - 600000 + n).toISOString() }, extra || {});
  for (let i = 1; i <= 300; i++) srv.racks[i] = hostRack(i);
  const C = dev(srv, 'T3'); const rn = await C.pullRacks(); const firstKB = C.meterReport().kinds.racks.recv;
  ok(rn === 300 && (await C.getRacks()).length === 300, 'first racks pull: ' + rn + ' racks, ' + firstKB + ' bytes');
  const rr = (await C.getRacks()).find(r => r.serial === '5'); ok(rr.line === '' && rr.doomReason === '' && rr.counted === true && rr.pieces === 140, 'empty fields come back as empty text, flags as true/false, names as the pages use them');
  const b0 = C.meterReport().kinds.racks.recv; const rn0 = await C.pullRacks(); const idle = C.meterReport().kinds.racks.recv - b0;
  ok(rn0 === 0 && idle <= 5, 'nothing changed: ' + rn0 + ' racks, ' + idle + ' bytes (the old overlap would have re-downloaded the whole cluster)');
  const bR1 = C.meterReport().kinds.racks.recv; srv.racks[7] = hostRack(7, { line: 'Line 3', updated_at: new Date(Date.now() + 5000).toISOString() });
  const rn2 = await C.pullRacks(); const delta = C.meterReport().kinds.racks.recv - bR1;
  ok(rn2 === 1 && delta < 600 && (await C.getRacks()).find(r => r.serial === '7').line === 'Line 3', 'one rack changed: pulled ' + rn2 + ' row, ' + delta + ' bytes (a full download is ' + firstKB + ')');
  // a row that committed late with an older time than the cursor is missed by a normal poll but caught by the sweep, and only that row is downloaded
  srv.racks[999] = hostRack(999, { updated_at: new Date(Date.now() + 4000).toISOString() });
  const miss = await C.pullRacks(); ok(miss === 0 && !(await C.getRacks()).some(r => r.serial === '999'), 'late-committed row is not seen by a normal poll');
  const bR2 = C.meterReport().kinds.racks.recv; const swept = await C.pullRacks({ sweep: true }); const sweepBytes = C.meterReport().kinds.racks.recv - bR2;
  ok(swept === 1 && (await C.getRacks()).some(r => r.serial === '999') && sweepBytes < 1500, 'sweep found it: ' + swept + ' row downloaded, ' + sweepBytes + ' bytes in total');
  ok(!('_u' in (await C.getRacks())[0]), 'the local bookkeeping field is not handed to the pages');  srv.docs['erp-feed-meta'] = { value: { location: 'Plant', weekStart: '2026-12-07', generated: '2026-12-09T12:00:00' }, updated_at: '2026-12-09T12:00:00.000Z' };
  const feed = await C.getFeed(); ok(feed.location === 'Plant' && feed.racks.length === 301 && feed.generated, 'getFeed gives the meta fields plus racks[] like erp-feed.json');
  // a refused entry (403) stays in the outbox, is not dropped, and does not hold the entries around it back
  srv = fakeServer(); const F = dev(srv, 'T9');
  srv.down = true; await F.addEntry({ t: 'hourly', n: 1, at: '2026-12-09T11:00:00' }); await F.addEntry({ t: 'forbidden', at: '2026-12-09T11:00:01' }); await F.addEntry({ t: 'hourly', n: 2, at: '2026-12-09T11:00:02' });
  await F.flush(); srv.down = false; const f1 = await F.flush(), s1 = await F.status();   // the first flush only lets the offline attempts finish
  ok(f1.sent === 2 && s1.pending === 1 && s1.failed === 0 && srv.entries.length === 2, 'refused entry: the two good ones went, the refused one waits (sent=' + f1.sent + ', pending=' + s1.pending + ', failed=' + s1.failed + ')');
  ok(/refused \(403\)/.test(s1.lastError), 'refused entry: the status says so (' + s1.lastError + ')');
  const c0 = srv.calls; const f2 = await F.flush(); ok(f2.sent === 0 && f2.pending === 1 && srv.calls === c0, 'refused entry: it rests, so the next flush does not hammer the server (calls +' + (srv.calls - c0) + ')');
  await F.addEntry({ t: 'hourly', n: 3, at: '2026-12-09T11:00:03' }); const f3 = await F.flush(); ok(f3.pending === 1 && srv.entries.length === 3, 'refused entry: a later entry still goes through (server rows=' + srv.entries.length + ')');
  const realNow = Date.now; Date.now = () => realNow() + 11 * 60000; srv.forbidKind = 'none'; const f4 = await F.flush(); Date.now = realNow;
  ok(f4.sent === 1 && f4.pending === 0 && srv.entries.length === 4, 'refused entry: tried again after the rest and sent once the server allows it (sent=' + f4.sent + ', pending=' + f4.pending + ')');
  // one entry by its id: the photo view must not download the whole stream
  srv = fakeServer(); const P1 = dev(srv, 'T10'), P2 = dev(srv, 'T11');
  for (let i = 0; i < 5; i++) await P1.addEntry({ t: 'photo', data: 'pic' + i, at: '2026-12-09T12:00:0' + i }, 'form:x:photo'); await P1.flush();
  const want = srv.entries[3], callsBefore = srv.calls, got = await P2.getEntry('form:x:photo', want.id);
  ok(got && got.data === 'pic3', 'one entry: read by its id from the server');
  ok((await P2.entries('form:x:photo')).length === 1, 'one entry: only that one is now on this PC, not the other four');
  const c1 = srv.calls; await P2.getEntry('form:x:photo', want.id); ok(srv.calls === c1, 'one entry: the second look uses the copy on this PC (no call)');
  ok((await P2.getEntry('form:x:photo', 'nope')) === null, 'one entry: an id that does not exist gives nothing');
  // guarded document write: of two PCs replacing the same version, one wins and the other is told
  srv = fakeServer(); const G1 = dev(srv, 'P1'), G2 = dev(srv, 'P2'), isRev = n => v => ((v && v.rev) || 0) === n;
  let gw1 = await G1.putDocIf('form:a', { rev: 1, by: 'P1' }, isRev(0)); ok(gw1.conflict === false && srv.docs['form:a'].value.by === 'P1', 'guarded write: a new document is written');
  let gw2 = await G2.putDocIf('form:a', { rev: 1, by: 'P2' }, isRev(0)); ok(gw2.conflict === true && gw2.value.by === 'P1' && srv.docs['form:a'].value.by === 'P1', 'guarded write: a second PC that still thinks it is new is refused and shown what is there');
  gw1 = await G1.putDocIf('form:a', { rev: 2, by: 'P1' }, isRev(1)); ok(gw1.conflict === false && srv.docs['form:a'].value.rev === 2, 'guarded write: the next revision goes through');
  srv.onDocRead = k => { srv.docs[k] = { value: { rev: 3, by: 'P1' }, updated_at: new Date(Date.now() + 99999).toISOString() }; };   // P1 lands between P2's read and P2's write
  gw2 = await G2.putDocIf('form:a', { rev: 3, by: 'P2' }, isRev(2)); ok(gw2.conflict === true && srv.docs['form:a'].value.by === 'P1' && gw2.value.by === 'P1', 'guarded write: written by someone else between the read and the write -> refused, theirs is kept');
  srv = fakeServer(); const G3 = dev(srv, 'P3'), G4 = dev(srv, 'P4'); srv.onDocRead = k => { srv.docs[k] = { value: { rev: 1, by: 'P4' }, updated_at: new Date().toISOString() }; };
  const gw3 = await G3.putDocIf('form:b', { rev: 1, by: 'P3' }, isRev(0)); ok(gw3.conflict === true && srv.docs['form:b'].value.by === 'P4', 'guarded write: a new document made by someone else in the same moment -> refused, theirs is kept');
  console.log(fails ? '\n' + fails + ' FAILED' : '\nALL PASSED'); process.exit(fails ? 1 : 0);
})().catch(e => { console.log('ERROR ' + e.stack); process.exit(1); });
