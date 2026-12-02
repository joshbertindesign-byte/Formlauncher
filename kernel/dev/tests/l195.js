// 0.74 Reports, step 1: a report is a library definition (kind report) with parameters and sections (a table from a structure, or a form);
// the definition is checked; a run works out a week, filters, groups, totals, sorts and limits; a section that fails says why and does not stop the rest;
// every run is an entry of report-runs, with a key (once: true runs it once); a structure used only by a report is not "unused"; retiring hides it;
// Admin > Reports lists, makes (publish), runs and prints; a plain user is refused.
const start = require('./dummies/base.js');
(async () => {
  const bad = [];
  const expect = (what, ok, got) => { if (!ok) bad.push(`${what}: ${typeof got === 'string' ? got : JSON.stringify(got)}`); };
  const A = await start({ seed: 'dummies/snap15b.json', at: '2026-11-24T09:00:00-06:00' });
  const { p, w, errs } = A;
  p.on('dialog', d => d.accept().catch(() => {}));
  await w(2500);

  // Data: a structure of scrap, with entries this week and one last week.
  await p.evaluate(async () => {
    await FP.defs.publish('structure', 'scrap', { label: 'Scrap', kind: 'records', sites: ['all'], containers: { line: {}, kg: { rule: 'sum' }, reason: {} } }, { note: 'test' });
    await FP.defs.load();
    const rec = (id, values) => FP.entry.record({ entry: 'scrap.add', item: { structure: 'scrap', id }, form: { id: 'x', version: 1 }, values });
    await rec('S-1', { line: 'L1', kg: 5, reason: 'Short' });
    await rec('S-2', { line: 'L1', kg: 7.5, reason: 'Warp' });
    await rec('S-3', { line: 'L2', kg: 2, reason: 'Short' });
    await FP.outbox.flush(); FP.current.clearCache();
  });
  const check = def => p.evaluate(d => FP.reports.check(d), def);
  const goodDef = {
    title: 'Scrap by line', sites: ['all'], params: [{ name: 'week', label: 'Week', type: 'week', default: 'thisWeek' }],
    sections: [
      { kind: 'table', title: 'Scrap by line', structure: 'scrap', window: { period: 'week' }, group: 'line', columns: [{ label: 'Pieces', field: 'id', total: 'count' }, { label: 'Kg', field: 'kg', total: 'sum', decimals: 1 }], sort: { by: 'Kg', dir: 'desc' } },
      { kind: 'table', title: 'Short only', structure: 'scrap', window: { period: 'all' }, filter: 'reason = "Short"', columns: [{ label: 'Scrap', field: 'id' }, { label: 'Line', field: 'line' }, { label: 'Double kg', formula: 'kg * 2', total: 'sum' }], sort: { by: 'Scrap' } },
      { kind: 'table', title: 'Nothing', structure: 'scrap', window: { period: 'days', days: 1 }, filter: 'kg > 100', columns: [{ label: 'ID', field: 'id' }] },
      { kind: 'table', title: 'Missing structure', structure: 'no-such', columns: [{ label: 'ID', field: 'id' }] },
    ] };

  // The definition check.
  expect('a good definition has no problem', (await check(goodDef)).length === 0, await check(goodDef));
  const cases = [
    [{}, /at least one section/], [{ sections: [{ kind: 'x' }] }, /kind must be form or table/], [{ sections: [{ kind: 'table', structure: 's', columns: [] }] }, /at least one column/],
    [{ sections: [{ kind: 'table', structure: 's', columns: [{ label: 'a', field: 'x', formula: '1' }] }] }, /not both/], [{ sections: [{ kind: 'table', structure: 's', filter: 'kg >', columns: [{ label: 'a', field: 'x' }] }] }, /filter/],
    [{ params: [{ name: 'Bad', type: 'week' }], sections: [{ kind: 'form', form: 'f' }] }, /name uses/], [{ params: [{ name: 'w', type: 'week', default: 'nextWeek' }], sections: [{ kind: 'form', form: 'f' }] }, /week default/],
    [{ sections: [{ kind: 'table', structure: 's', window: { period: 'week', param: 'zzz' }, columns: [{ label: 'a', field: 'x' }] }] }, /names the parameter zzz/], [{ sections: [{ kind: 'table', structure: 's', window: { period: 'days' }, columns: [{ label: 'a', field: 'x' }] }] }, /days/],
  ];
  for (const [d, re] of cases) { const pr = (await check(d)).join(' | '); expect(`a bad definition is refused: ${re}`, re.test(pr), pr); }
  // The kind goes through the library: publishing checks it.
  const refused = await p.evaluate(async () => FP.defs.publish('report', 'bad-one', { sites: ['all'], sections: [] }, { note: 'x' }).then(() => 'TOOK', e => e.message));
  expect('publish refuses a bad report', /problem|section|Not|at least/i.test(refused) && refused !== 'TOOK', refused);
  const pub = await p.evaluate(async d => { const r = await FP.defs.publish('report', 'scrap-week', d, { note: 'test' }); await FP.defs.load(); return { v: r && r.version, there: !!FP.defs.get('report', 'scrap-week'), listed: FP.reports.list().map(x => x.id) }; }, goodDef);
  expect('a report publishes, loads and is listed', pub.there && pub.listed.includes('scrap-week'), pub);

  // Parameters.
  const rp = await p.evaluate(() => { const d = FP.defs.get('report', 'scrap-week').def; return { def: FP.reports.resolveParams(d, {}), lastWeek: FP.reports.resolveParams({ params: [{ name: 'w', type: 'week', default: 'lastWeek' }] }, {}), snap: FP.reports.resolveParams(d, { week: '2026-11-26' }), bad: (() => { try { FP.reports.resolveParams(d, { week: 'abc' }); return null; } catch (e) { return e.message; } })() }; });
  expect('thisWeek is the Monday of the week (24 Nov 2026 is a Tuesday)', rp.def.week === '2026-11-23' && rp.lastWeek.w === '2026-11-16' && rp.snap.week === '2026-11-23' && /choose a week/.test(rp.bad || ''), rp);

  // Running.
  const r = await p.evaluate(() => FP.reports.run('scrap-week', {}, { caller: { kind: 'test' } }));
  const s0 = r.sections[0], s1 = r.sections[1], s2 = r.sections[2], s3 = r.sections[3];
  expect('the run names the report, version and parameters', r.report.id === 'scrap-week' && r.params.week === '2026-11-23' && r.key === 'scrap-week:week=2026-11-23', r);
  expect('grouped: a row per line, count and kg summed, largest kg first', s0.kind === 'table' && JSON.stringify(s0.rows) === JSON.stringify([['L1', '2', '12.5'], ['L2', '1', '2.0']]) && s0.head.join() === 'line,Pieces,Kg', s0);
  expect('filtered, a formula column, a total and a sort', JSON.stringify(s1.rows) === JSON.stringify([['S-1', 'L1', '10'], ['S-3', 'L2', '4']]) && JSON.stringify(s1.totals) === JSON.stringify(['', '', '14']), s1);
  expect('an empty table says so (no rows)', s2.kind === 'table' && s2.rows.length === 0 && s2.count === 0, s2);
  expect('a section that fails says why and the rest still ran', s3.kind === 'problem' && /no structure no-such/.test(s3.message) && r.problems.length === 1 && s0.rows.length === 2, s3);
  // The week window leaves other weeks out: ask for last week.
  const last = await p.evaluate(() => FP.reports.run('scrap-week', { week: '2026-11-16' }, { record: false }));
  expect('last week has no scrap', last.sections[0].rows.length === 0 && last.key === 'scrap-week:week=2026-11-16', last.sections[0]);
  // The run is recorded; once-only.
  const runs = await p.evaluate(() => FP.reports.runs(10));
  expect('the run is an entry of report-runs with its key, caller and state', runs.some(x => x.key === 'scrap-week:week=2026-11-23' && x.caller.kind === 'test' && x.state === 'problems' && x.version === 1), runs);
  expect('a run with record: false leaves no entry', !runs.some(x => x.key === 'scrap-week:week=2026-11-16'), runs);
  await p.evaluate(async () => { const d = FP.defs.get('report', 'scrap-week'); await FP.defs.publish('report', 'scrap-ok', Object.assign({}, d.def, { sections: d.def.sections.slice(0, 2) }), { note: 't' }); await FP.defs.load(); });
  const o1 = await p.evaluate(() => FP.reports.run('scrap-ok', {}, { once: true }));
  const o2 = await p.evaluate(() => FP.reports.run('scrap-ok', {}, { once: true }));
  expect('once: the first run happens, the second with the same key does nothing', !o1.skipped && o2.skipped === true && o2.existing && o2.existing.state === 'done', { o1: o1.skipped, o2 });
  const o3 = await p.evaluate(() => FP.reports.run('scrap-ok', { week: '2026-11-16' }, { once: true }));
  expect('another week is another key', !o3.skipped, o3.key);
  // Rendering.
  const html = await p.evaluate(async () => { const h = document.createElement('div'); document.body.appendChild(h); await FP.reports.render(await FP.reports.run('scrap-week', {}, { record: false }), h); const t = h.innerText.replace(/\s+/g, ' '); h.remove(); return t; });
  expect('it renders titles, tables, totals and the failed section', /Scrap by line/.test(html) && /L1 2 12\.5/.test(html) && /Total/.test(html) && /Nothing in this period/.test(html) && /could not be made/.test(html), html);

  // Used only by a report: not unused; retired report leaves the list.
  const un = await p.evaluate(async () => (await FP.defs.unused()).map(u => u.kind + '/' + u.id));
  expect('a structure only a report reads is not offered for retiring', !un.includes('structure/scrap'), un);
  await p.evaluate(async () => { await FP.defs.retire('report', 'scrap-ok', { basedOn: FP.defs.get('report', 'scrap-ok').version, note: 't' }); await FP.defs.load(); });
  const afterRetire = await p.evaluate(async () => ({ listed: FP.reports.list().map(x => x.id), run: await FP.reports.run('scrap-ok', {}, { record: false }).then(() => 'RAN', e => e.message) }));
  expect('a retired report is not listed and does not run', !afterRetire.listed.includes('scrap-ok') && /retired/.test(afterRetire.run), afterRetire);

  // Admin > Reports.
  await p.click('.fpe-adminbtn:not(.fpe-helpbtn)'); await w(1500);
  await p.locator('.fpa-tabs button:text-is("Reports")').click(); await w(1500);
  expect('the list shows the report', await p.$('.fpa-report-row[data-report="scrap-week"]') !== null, await p.$eval('.fpa-reports', x => x.innerText));
  await p.click('.fpa-report-new'); await w(800);
  await p.fill('.fpa-report-edit input[placeholder^="a short name"]', 'ui-report');
  await p.fill('.fpa-report-edit input[placeholder^="e.g. Weekly"]', 'Made in the editor');
  await p.click('.fpa-report-publish'); await w(2500);
  expect('a report is made and published from the pane', await p.$('.fpa-report-row[data-report="ui-report"]') !== null, await p.$eval('.fpa-report-edit, .fpa-reports', x => x.innerText.slice(0, 300)));
  await p.click('.fpa-report-row[data-report="scrap-week"] .fpa-report-run'); await w(800);
  await p.click('.fpa-report-go'); await w(2500);
  const out = await p.$eval('.fpa-report-out', x => x.innerText.replace(/\s+/g, ' '));
  expect('Run shows the report', /Scrap by line/.test(out) && /L1/.test(out), out);
  await w(500);
  const hist = await p.$eval('.fpa-report-history', x => x.innerText.replace(/\s+/g, ' '));
  const hb = await p.$eval('.fpa-report-go', x => x.getBoundingClientRect().height);
  expect('the buttons are 48 px targets', hb >= 47.5, hb);
  await p.screenshot({ path: './out/l195-reports.png' });
  // History is repainted by the next paint; it holds the run just made.
  await p.locator('.fpa-tabs button:text-is("Records")').click(); await w(500); await p.locator('.fpa-tabs button:text-is("Reports")').click(); await w(1500);
  const hist2 = await p.$eval('.fpa-report-history', x => x.innerText.replace(/\s+/g, ' '));
  expect('the history lists runs with their key', /scrap-week:week=2026-11-23/.test(hist2), hist2);
  await p.evaluate(() => FP.users.create({ name: 'Pat Operator', roles: ['user'], tempPin: '918273' }));
  await A.snapshot('out/l195snap.json'); await A.b.close();

  // A plain user: refused.
  const { b, p: u, w: w2, errs: e3 } = await start({ seed: 'out/l195snap.json', at: '2026-11-24T10:00:00-06:00' });
  u.on('dialog', d => d.accept().catch(() => {}));
  await w2(2500);
  await u.evaluate(async () => { const id = (await FP.users.list()).find(x => x.name === 'Pat Operator').id; await FP.users.changePin(id, '918273', '735194'); await FP.users.signOut(); await FP.users.signIn(id, '735194'); });
  const page = await u.evaluate(async () => { const h = document.createElement('div'); document.body.appendChild(h); await FP.editor.admin(h, { section: 'reports' }); return h.innerText; });
  expect('the Admin page is refused for a plain user', /This page is for admins/.test(page) && !/New report/.test(page), page);
  e3.forEach(x => bad.push('plain user: ' + x));
  await b.close();
  errs.forEach(x => bad.push('page: ' + x));
  console.log('errs      :', JSON.stringify(bad));
  if (bad.length) process.exit(1);
})().catch(e => { console.error('FAIL', e && e.stack || e); process.exit(1); });
