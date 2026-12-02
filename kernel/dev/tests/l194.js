// 0.73 Data health check and restore from a backup (Admin > Health): the check finds empty, unreadable and missing files and a runtime that doesn't
// match its install; a backup (a folder, or a zip with its own folder level and backslashes) is compared with the share; "fill the gaps" adds missing
// files and replaces only damaged ones; "replace" replaces every file that differs; "new" copies into an empty folder. A replaced file is kept in
// _before-restore-<time>. Nothing is deleted; a plain user cannot restore; the Admin pane drives it.
const start = require('./dummies/base.js');
(async () => {
  const bad = [];
  const expect = (what, ok, got) => { if (!ok) bad.push(`${what}: ${typeof got === 'string' ? got : JSON.stringify(got)}`); };
  const A = await start({ seed: 'dummies/snap15b.json', at: '2026-11-24T09:00:00-06:00' });
  const { p, w, errs } = A;
  p.on('dialog', d => d.accept().catch(() => {}));
  await w(2500);

  // Helpers in the page: copy a tree, list files, read/write text, make a zip.
  await p.evaluate(() => {
    const H = window.__h = {};
    H.walk = async (dir, pre = '', out = []) => { for await (const [n, h] of dir.entries()) { if (h.kind === 'directory') await H.walk(h, pre + n + '/', out); else out.push([pre + n, h]); } return out; };
    H.get = async (dir, path, create) => { const parts = path.split('/'); const name = parts.pop(); let d = dir; for (const x of parts) d = await d.getDirectoryHandle(x, { create: !!create }); return d.getFileHandle(name, { create: !!create }); };
    H.put = async (dir, path, text) => { const fh = await H.get(dir, path, true); const wr = await fh.createWritable(); await wr.write(text); await wr.close(); };
    H.text = async (dir, path) => { try { return await (await (await H.get(dir, path)).getFile()).text(); } catch (_) { return null; } };
    H.copy = async (from, to, pre) => { for (const [path, fh] of await H.walk(from)) if (!/^(_health|_before)/.test(path)) await H.put(to, (pre || '') + path, await (await fh.getFile()).text()); };
    H.rm = async (dir, path) => { const parts = path.split('/'); const name = parts.pop(); let d = dir; for (const x of parts) d = await d.getDirectoryHandle(x); await d.removeEntry(name); };
    H.sha = async text => Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))), b => b.toString(16).padStart(2, '0')).join('');
    // a stored (uncompressed) zip: names as given (the test uses backslashes and one folder level)
    H.zip = async (entries) => { const te = new TextEncoder(); const parts = [], central = []; let off = 0; const u16 = n => [n & 255, (n >> 8) & 255], u32 = n => [n & 255, (n >> 8) & 255, (n >> 16) & 255, (n >>> 24) & 255];
      for (const [name, text] of entries) { const nb = te.encode(name), db = te.encode(text);
        const lh = new Uint8Array([0x50, 0x4b, 3, 4, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, ...u32(db.length), ...u32(db.length), ...u16(nb.length), 0, 0, ...nb, ...db]);
        central.push(new Uint8Array([0x50, 0x4b, 1, 2, 20, 0, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, ...u32(db.length), ...u32(db.length), ...u16(nb.length), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, ...u32(off), ...nb]));
        parts.push(lh); off += lh.length; }
      const cd = central.reduce((n, c) => n + c.length, 0);
      return new Blob([...parts, ...central, new Uint8Array([0x50, 0x4b, 5, 6, 0, 0, 0, 0, ...u16(entries.length), ...u16(entries.length), ...u32(cd), ...u32(off), 0, 0])], { type: 'application/zip' }); };
  });
  // A small runtime in the live share (and so in every backup): releases.js and one release with a manifest.
  await p.evaluate(async () => {
    const R = window.__root, H = window.__h;
    const js = '/* a */ window.x=1;\n';
    await H.put(R, 'launch.html', '<html></html>');
    await H.put(R, 'runtime/releases.js', 'window.FP_RELEASES = ' + JSON.stringify({ current: '9.9.9', kept: ['9.9.9'] }) + ';\n');
    await H.put(R, 'runtime/9.9.9/a.js', js);
    // as the installer lays a release out: .js in the release folder, boot.js and the page shells at the top of runtime/, the release's own page files only in its zip
    await H.put(R, 'runtime/boot.js', '/* boot */');
    await H.put(R, 'runtime/launcher.html', '<html>launcher shell</html>');
    await H.put(R, 'runtime/9.9.9/release.json', JSON.stringify({ version: '9.9.9', files: { 'a.js': await H.sha(js), 'boot.js': await H.sha('/* boot */'), 'shell-launcher.html': await H.sha('<html>launcher shell</html>'), 'launcher.html': await H.sha('not installed anywhere') } }));
  });
  const files = () => p.evaluate(async () => (await window.__h.walk(window.__root)).map(x => x[0]));
  const all = await files();
  const days = all.filter(f => /^data\/[^/]+\/\d{4}-\d{2}-\d{2}\/[^/]+\.jsonl$/.test(f));
  const libs = all.filter(f => /^library\/.+\.json$/.test(f));
  expect('the seed has day files and library files to damage', days.length >= 3 && libs.length >= 2, { days: days.length, libs: libs.length });
  const day0 = days[0], day1 = days[1], day2 = days[2], lib0 = libs[0];

  // 1. The check on a healthy share: no problem.
  let r = await p.evaluate(() => FP.health.check());
  expect('a healthy share has no problem', r.counts.problem === 0 && r.worst !== 'problem' && r.items.some(i => i.area === 'Runtime' && i.level === 'good'), r.items.filter(i => i.level === 'problem'));
  expect('and it wrote its small report', await p.evaluate(async () => !!(await FP.files.readJson(['_health'], 'last-check.json'))), 'no report');

  // The backup: a copy inside a folder, as a dated backup folder is.
  await p.evaluate(async () => { window.__bk = window.__newDir('2026-11-24_020000'); await window.__h.copy(window.__root, window.__bk); });

  // Damage the live share: an empty day file, an unreadable library file, a missing day file; a newer entry in another day file; a file only here; a wrong runtime file.
  const before2 = await p.evaluate(path => window.__h.text(window.__root, path), day2);
  await p.evaluate(async ([d0, d1, d2, l0]) => {
    const R = window.__root, H = window.__h;
    await H.put(R, d0, '');
    await H.put(R, l0, '{"half": ');
    await H.rm(R, d1);
    await H.put(R, d2, (await H.text(R, d2)) + '{"v":1,"entryId":"NEWER-1","entry":"x.y","writtenAt":"2026-11-24T08:59:00Z"}\n');
    await H.put(R, 'data/only-here/2026-11-24/T9.jsonl', '{"a":1}\n');
    await H.put(R, 'runtime/9.9.9/a.js', '/* changed */');
    await H.put(R, 'runtime/launcher.html', '<html>changed</html>');
  }, [day0, day1, day2, lib0]);
  r = await p.evaluate(() => FP.health.check());
  const probs = r.items.filter(i => i.level === 'problem').map(i => i.path);
  expect('the check finds the empty day file', probs.includes(day0), probs);
  expect('and the unreadable library file', probs.includes(lib0), probs);
  expect('and the changed runtime files (a release file, and a page shell kept at the top of runtime)', probs.includes('runtime/9.9.9/a.js') && probs.includes('runtime/launcher.html') && !probs.includes('runtime/boot.js') && !probs.some(x => /launcher\.html$/.test(x) && x !== 'runtime/launcher.html'), probs);
  expect('the worst is a problem', r.worst === 'problem', r.worst);
  expect('a missing day file is not seen by the check alone (it is gone), the files that are there still read', !probs.includes(day1) && !probs.includes(day2), probs);

  // 2. A backup folder: compare.
  let src = await p.evaluate(async () => { const s = await FP.health.fromDir(window.__bk); window.__src = s; return { n: s.files.size, name: s.name }; });
  expect('the backup folder is read from its top', src.n > 10 && src.name === '2026-11-24_020000', src);
  let plan = await p.evaluate(() => FP.health.compare(window.__src));
  expect('compare: the deleted day file is only in the backup', plan.onlyBackup.includes(day1), plan.onlyBackup);
  expect('the damaged files differ and are marked damaged', plan.damaged.some(d => d.path === day0) && plan.damaged.some(d => d.path === lib0), plan.damaged);
  expect('the file with a newer entry differs but is not damaged', plan.differ.includes(day2) && !plan.damaged.some(d => d.path === day2), plan);
  expect('a file only here is only here', plan.onlyLive.includes('data/only-here/2026-11-24/T9.jsonl'), plan.onlyLive);
  expect('nothing from _health is compared', ![].concat(plan.onlyBackup, plan.onlyLive, plan.differ).some(x => x.startsWith('_health')), plan);

  // 3. Fill the gaps: missing and damaged only.
  const rep = await p.evaluate(() => FP.health.restore(window.__src, { mode: 'gaps' }));
  expect('gaps: the report says what it did', rep.verified && rep.mode === 'gaps' && rep.copied === plan.onlyBackup.length && rep.replaced === 3 && rep.leftAlone === 1, rep);
  const st = await p.evaluate(async ([d0, d1, d2, l0]) => { const R = window.__root, H = window.__h; return { d0: (await H.text(R, d0) || '').length > 0, d1: (await H.text(R, d1) || '').length > 0, l0: await H.text(R, l0), d2: await H.text(R, d2), only: await H.text(R, 'data/only-here/2026-11-24/T9.jsonl') }; }, [day0, day1, day2, lib0]);
  expect('gaps: the empty, missing and unreadable files are back', st.d0 && st.d1 && /^\s*[\[{]/.test(st.l0 || '') && !/half": $/.test(st.l0), st);
  expect('gaps: the good file with the newer entry stays as it is, and the file only here too', /NEWER-1/.test(st.d2 || '') && st.only === '{"a":1}\n', st);
  const aside = (await files()).filter(f => f.startsWith('_before-restore-'));
  expect('gaps: each replaced file is kept first', aside.some(f => f.endsWith('/' + lib0)) && aside.some(f => f.endsWith('/' + day0)), aside);
  expect('gaps: a restore report is written', (await files()).some(f => /^_health\/restore-/.test(f)), await files());
  r = await p.evaluate(() => FP.health.check());
  expect('after the gaps are filled only the runtime page file is left (a page file at the top of runtime differs normally after an update, so the gaps are not filled with it)', r.items.filter(i => i.level === 'problem').map(i => i.path).join() === 'runtime/launcher.html', r.items.filter(i => i.level === 'problem'));

  // 4. Replace: every file that differs, with a copy of the newer one kept.
  plan = await p.evaluate(() => FP.health.compare(window.__src));
  expect('the newer file still differs (other files may too: sign-ins are written as the test runs), none damaged', plan.differ.includes(day2) && plan.damaged.length === 0 && plan.onlyBackup.length === 0, plan);
  const rep2 = await p.evaluate(() => FP.health.restore(window.__src, { mode: 'replace' }));
  expect('replace: the files that differ are replaced and kept aside', rep2.verified && rep2.replaced === plan.differ.length && rep2.keptAside === plan.differ.length && /^_before-restore-/.test(rep2.asideFolder), rep2);
  const back = await p.evaluate(async ([d2, folder]) => ({ now: await window.__h.text(window.__root, d2), kept: await window.__h.text(window.__root, folder + '/' + d2) }), [day2, rep2.asideFolder]);
  r = await p.evaluate(() => FP.health.check());
  expect('replace puts the page file back too: no problem left', r.counts.problem === 0, r.items.filter(i => i.level === 'problem'));
  expect('replace: the file is the backup\'s and the newer one is kept', !/NEWER-1/.test(back.now) && back.now.length === before2.length && /NEWER-1/.test(back.kept), { now: back.now.length, kept: back.kept && back.kept.length });

  // 5. A new empty folder.
  const nw = await p.evaluate(async () => {
    const t = window.__newDir('Restored'); const rp = await FP.health.restore(window.__src, { mode: 'new', target: t });
    const copied = (await window.__h.walk(t)).map(x => x[0]);
    const again = await FP.health.restore(window.__src, { mode: 'new', target: t }).then(() => 'TOOK', e => e.message);
    const self = await FP.health.restore(window.__src, { mode: 'new', target: window.__root }).then(() => 'TOOK', e => e.message);
    const ck = await FP.health.check({ root: t });
    return { rp, n: copied.length, again, self, ck: ck.counts, live: (await window.__h.walk(window.__root)).length };
  });
  expect('new: every file is copied and verified', nw.rp.verified && nw.rp.mode === 'new' && nw.n >= plan.same, nw);
  expect('new: the new folder checks healthy', nw.ck.problem === 0, nw.ck);
  expect('new: a folder that is not empty is refused, and so is the data folder itself', /not empty/.test(nw.again) && /data folder itself|not empty/.test(nw.self), nw);

  // 6. A zip with its own folder level and backslashes is read from its top.
  const zsrc = await p.evaluate(async () => {
    const entries = [];
    for (const [path, fh] of await window.__h.walk(window.__bk)) entries.push(['2026-11-24_020000\\' + path.replace(/\//g, '\\'), await (await fh.getFile()).text()]);
    entries.push(['2026-11-24_020000\\', '']);
    const blob = await window.__h.zip(entries); blob.name = 'backup.zip';
    const s = await FP.health.fromZip(new File([blob], 'backup.zip'));
    return { n: s.files.size, hasData: Array.from(s.files.keys()).some(k => /^data\//.test(k)), launch: s.files.has('launch.html'), name: s.name };
  });
  expect('a zip is read from where launch.html and data are', zsrc.hasData && zsrc.launch && zsrc.n > 10 && zsrc.name === 'backup.zip', zsrc);
  const notBackup = await p.evaluate(async () => { const d = window.__newDir('x'); await window.__h.put(d, 'notes/a.txt', 'hi'); return FP.health.fromDir(d).then(() => 'TOOK', e => e.message); });
  expect('something that is not a backup of the share is refused', /does not look like a backup/.test(notBackup), notBackup);

  // 7. The Admin pane, with a zip.
  await p.evaluate(async (gone) => {
    await window.__h.put(window.__root, 'data/only-here/2026-11-24/T9.jsonl', '');   // only here: never touched
    await window.__h.rm(window.__root, gone);   // a fresh gap to fill
    const entries = []; for (const [path, fh] of await window.__h.walk(window.__bk)) entries.push([path, await (await fh.getFile()).text()]);
    const blob = await window.__h.zip(entries);
    window.showOpenFilePicker = async () => [{ getFile: async () => new File([blob], 'backup.zip') }];
  }, day1);
  await p.click('.fpe-adminbtn:not(.fpe-helpbtn)'); await w(1500);
  await p.locator('.fpa-tabs button:text-is("Health")').click(); await w(1200);
  await p.click('.fpa-health-go'); await w(2500);
  let t = await p.$eval('.fpa-health-check', x => x.innerText.replace(/\s+/g, ' '));
  expect('the pane shows the check', /files/.test(t) && await p.$('.fpa-health-sum'), t);
  await p.click('.fpa-health-zip'); await w(2500);
  t = await p.$eval('.fpa-health-restore', x => x.innerText.replace(/\s+/g, ' '));
  expect('the pane shows the comparison and the three ways', /backup\.zip/.test(t) && /Fill the gaps/.test(t) && /new empty folder/.test(t) && /Replace from the backup/.test(t), t);
  await p.click('.fpa-health-gaps'); await w(3000);
  t = await p.$eval('.fpa-health-restore', x => x.innerText.replace(/\s+/g, ' '));
  expect('the pane says what the restore did', /Gaps filled: 1 added/.test(t) && /read back/.test(t), t);
  const restored = await p.evaluate(() => window.__h.text(window.__root, 'data/only-here/2026-11-24/T9.jsonl'));
  expect('a file empty here and absent in the backup is not touched by it (nothing is deleted)', restored === '', restored);
  // Replace asks for the word.
  await p.click('.fpa-health-zip'); await w(2500);
  const h1 = await p.$eval('.fpa-health-replace', x => x.getBoundingClientRect().height);
  expect('the buttons are 48 px targets', h1 >= 47.5, h1);
  await p.click('.fpa-health-replace'); await w(500);
  expect('replace without the word does nothing', !/Replaced/.test(await p.$eval('.fpa-health-restore', x => x.innerText)), 'it ran');

  // 8. A plain user cannot restore.
  await p.evaluate(async () => { await FP.users.create({ name: 'Pat Operator', roles: ['user'], tempPin: '918273' }); });
  const snapOk = await A.snapshot('out/l194snap.json'); await A.b.close();
  const { b, p: u, w: w2, errs: e3 } = await start({ seed: 'out/l194snap.json', at: '2026-11-24T10:00:00-06:00' });
  u.on('dialog', d => d.accept().catch(() => {}));
  await w2(2500);
  await u.evaluate(async () => { const id = (await FP.users.list()).find(x => x.name === 'Pat Operator').id; await FP.users.changePin(id, '918273', '735194'); await FP.users.signOut(); await FP.users.signIn(id, '735194'); });
  const refused = await u.evaluate(async () => FP.health.restore({ name: 'x', files: new Map() }, { mode: 'gaps' }).then(() => 'TOOK', e => e.message));
  expect('a plain user cannot restore', /Only an admin/.test(refused), refused);
  const page = await u.evaluate(async () => { const h = document.createElement('div'); document.body.appendChild(h); await FP.editor.admin(h, { section: 'health' }); return h.innerText; });
  expect('and the Admin page is refused', /This page is for admins/.test(page) && !/Restore the whole share/.test(page), page);
  e3.forEach(x => bad.push('plain user: ' + x));
  await b.close();
  errs.forEach(x => bad.push('page: ' + x));
  console.log('errs      :', JSON.stringify(bad));
  if (bad.length) process.exit(1);
})().catch(e => { console.error('FAIL', e && e.stack || e); process.exit(1); });
