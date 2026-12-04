/* Form Platform: the data health check and restore from a backup (0.73, roadmap: data-health-and-restore)
 * Load after fp-updates.js, before fp-admin.js (the editor only).
 *
 * The check only reads. The restore copies a whole backup (a dated folder, or a zip made by ops/backup) back over the
 * share, in one of three ways, and never deletes: a file it overwrites is first copied to _before-restore-<time>/.
 *
 *   FP.health.check({ root?, progress? })      { at, files, bytes, lines, items: [{ level: 'good'|'warn'|'problem', area, text, path }], counts }
 *   FP.health.fromDir(handle) / fromZip(blob)  a backup source: { name, files: Map path → { size, read() } }, rooted where launch.html / data / library are
 *   FP.health.compare(src)                     what the backup and the live share hold: { onlyBackup, onlyLive, differ, damaged, same, newestBackup, newestLive }
 *   FP.health.restore(src, { mode, target?, progress? })   mode 'gaps' | 'replace' | 'new' (target: an empty folder handle); admin only
 *
 * Whole share: every file, runtime and users included. Left alone, always: _before-restore-* and _health in the live folder.
 */
(function () {
  'use strict';

  const FP = window.FP;
  if (!FP || !FP.files || !FP.folder || !FP.users || !FP.updates) throw new Error('Load fp-updates.js before fp-health.js');

  const ASIDE = /^_before-restore-/;
  const REPORTS = '_health';
  const skipTop = name => ASIDE.test(name) || name === REPORTS;
  const dec = new TextDecoder();
  const enc = new TextEncoder();
  const stamp = () => new Date().toISOString().replace(/[:.]/g, '-').slice(0, 19);
  const DAY_RE = /^data\/[^/]+\/(\d{4}-\d{2}-\d{2})\//;

  async function readBytes(fh) {
    for (let i = 0; ; i++) {
      try { return new Uint8Array(await (await fh.getFile()).arrayBuffer()); }
      catch (e) { if (i >= 3) throw e; await new Promise(r => setTimeout(r, 150 * (i + 1))); }
    }
  }

  /* ---------- Sources ---------- */
  /* Every file under a folder handle: path → { size, read }. `skip(name)` leaves out top-level names. */
  async function fromDir(handle, skip) {
    const files = new Map();
    const walk = async (dir, prefix, top) => {
      for await (const [name, h] of dir.entries()) {
        if (top && skip && skip(name)) continue;
        if (h.kind === 'directory') await walk(h, prefix + name + '/', false);
        else { const f = await h.getFile(); files.set(prefix + name, { size: f.size, read: () => readBytes(h) }); }
      }
    };
    await walk(handle, '', true);
    return files;
  }

  /* A backup may hold the share at its top or inside one or two folders (a dated folder, a zip's own folder): find where. */
  function rootOf(paths) {
    const prefixes = new Set(['']);
    paths.forEach(p => { const seg = p.split('/'); for (let n = 1; n <= Math.min(2, seg.length - 1); n++) prefixes.add(seg.slice(0, n).join('/') + '/'); });
    const looks = pre => paths.some(p => p === pre + 'launch.html' || p.startsWith(pre + 'data/') || p.startsWith(pre + 'library/') || p.startsWith(pre + 'runtime/'));
    return Array.from(prefixes).sort((a, b) => a.length - b.length).find(looks);
  }
  function rooted(name, all) {
    const pre = rootOf(Array.from(all.keys()));
    if (pre == null) throw new Error('This does not look like a backup of the share: no launch.html, data, library or runtime folder in it.');
    const files = new Map();
    all.forEach((v, k) => { if (k.startsWith(pre)) { const rel = k.slice(pre.length); const top = rel.split('/')[0]; if (rel && !skipTop(top)) files.set(rel, v); } });
    if (!files.size) throw new Error('The backup holds no files.');
    return { name, files };
  }
  async function sourceFromDir(handle) { return rooted(handle.name || 'the chosen folder', await fromDir(handle)); }
  async function sourceFromZip(blob) {
    const z = await FP.updates.readZip(blob);
    const all = new Map();
    z.forEach((bytes, k) => all.set(k.replace(/\\/g, '/'), { size: bytes.length, read: async () => bytes }));
    return rooted(blob.name || 'the chosen zip', all);
  }

  /* ---------- Reading a file for damage ---------- */
  /* Why a file is damaged, or null. Zero bytes (what a failed sync leaves), a .json that doesn't parse, a .jsonl with a changed line. */
  async function damage(path, bytes) {
    if (path.endsWith('.txt') || path.endsWith('.gz')) return null;
    if (!bytes.length) return 'it is empty (0 bytes)';
    if (path.endsWith('.json')) { try { JSON.parse(dec.decode(bytes)); return null; } catch (_) { return 'it is not readable as JSON'; } }
    if (path.endsWith('.jsonl')) {
      const text = dec.decode(bytes);
      const lines = text.split('\n').filter(l => l.trim());
      const bad = [];
      lines.forEach((l, i) => { try { JSON.parse(l); } catch (_) { if (i !== lines.length - 1) bad.push(i + 1); } });
      if (bad.length) return `line ${bad.slice(0, 3).join(', ')} can't be read`;
      const ch = await FP.files.verifyChain(text);
      if (ch.broken.length) return `line ${ch.broken.slice(0, 3).join(', ')} doesn't match the line before it (changed after it was saved)`;
    }
    return null;
  }

  /* ---------- The check ---------- */
  async function check(opts) {
    opts = opts || {};
    const root = opts.root || FP.folder.handle;
    if (!root) throw new Error('No data folder connected.');
    const live = root === FP.folder.handle;
    const items = [];
    const add = (level, area, text, path) => items.push({ level, area, text, path: path || null });
    const files = await fromDir(root, skipTop);
    const out = { at: new Date().toISOString(), files: files.size, bytes: 0, lines: 0, items, counts: { good: 0, warn: 0, problem: 0 } };

    // Layout.
    const tops = new Set(Array.from(files.keys()).map(p => p.split('/')[0]));
    if (!files.has('launch.html')) add('problem', 'Layout', 'launch.html is missing from the top of the folder: terminals have nothing to open.', 'launch.html');
    if (!tops.has('runtime')) add('problem', 'Layout', 'The runtime folder is missing: the platform cannot start.', 'runtime');
    if (!tops.has('library')) add('warn', 'Layout', 'There is no library folder: no forms or structures have been published here.', 'library');
    if (!tops.has('data')) add('warn', 'Layout', 'There is no data folder: nothing has been saved here yet.', 'data');

    // Runtime: the release that runs has all its files, as the installer wrote them.
    const rel = files.get('runtime/releases.js');
    if (rel) {
      let cur = null;
      try { cur = JSON.parse(/window\.FP_RELEASES = (\{[\s\S]*\});/.exec(dec.decode(await rel.read()))[1]).current; } catch (_) { cur = null; }
      if (!cur) add('problem', 'Runtime', 'runtime/releases.js cannot be read: the platform does not know which release to run.', 'runtime/releases.js');
      else {
        const m = files.get(`runtime/${cur}/release.json`);
        let man = null;
        try { man = m ? JSON.parse(dec.decode(await m.read())) : null; } catch (_) { man = null; }
        if (!man || !man.files) add('problem', 'Runtime', `Release ${cur} is missing its release.json: it cannot start.`, `runtime/${cur}/release.json`);
        else {
          let wrong = 0;
          // Where the installer puts each file: the .js files in the release's folder; boot.js and the three page shells (named
          // shell-*.html in the release) at the top of runtime/; the release's own launcher.html, editor.html and kernel-test.html are only in its zip.
          const SHELLS = { 'shell-launcher.html': 'launcher.html', 'shell-editor.html': 'editor.html', 'shell-kernel-test.html': 'kernel-test.html' };
          const where = name => name === 'boot.js' ? 'runtime/boot.js' : SHELLS[name] ? `runtime/${SHELLS[name]}` : /\.js$/.test(name) ? `runtime/${cur}/${name}` : null;
          let checked = 0;
          for (const [name, hash] of Object.entries(man.files)) {
            const at = where(name);
            if (!at) continue;
            checked++;
            const f = files.get(at);
            if (!f) { wrong++; add('problem', 'Runtime', `Release ${cur}: ${at.replace(/^runtime\//, '')} is missing.`, at); continue; }
            if (window.crypto && crypto.subtle) {
              const got = Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', await f.read())), b => b.toString(16).padStart(2, '0')).join('');
              if (got !== hash) { wrong++; add('problem', 'Runtime', `Release ${cur}: ${at.replace(/^runtime\//, '')} is not as installed (damaged or changed).`, at); }
            }
          }
          if (!wrong) add('good', 'Runtime', `Release ${cur}: all ${checked} installed files are as installed.`);
        }
      }
    } else if (tops.has('runtime')) add('problem', 'Runtime', 'runtime/releases.js is missing: the platform does not know which release to run.', 'runtime/releases.js');

    // Every file: empty, unreadable, changed after saving, conflict copies, dated in the future.
    const todayPlus = new Date(Date.now() + 36 * 3600000).toISOString().slice(0, 10);
    let n = 0, bad = 0, jsonl = 0, chained = 0;
    for (const [path, f] of files) {
      n++;
      if (opts.progress && n % 25 === 0) opts.progress(n, files.size);
      out.bytes += f.size;
      if (/ \(\d+\)\.[a-z]+$|conflict/i.test(path)) { add('warn', 'Sync damage', 'Looks like a sync conflict copy (the platform ignores it).', path); }
      const day = DAY_RE.exec(path);
      if (day && day[1] > todayPlus) add('warn', 'Dates', `Dated ${day[1]}, in the future: a clock was wrong when this was saved.`, path);
      if (!/\.(jsonl?|txt|gz)$/.test(path)) continue;
      let bytes;
      try { bytes = await f.read(); } catch (e) { bad++; add('problem', 'Files', `Cannot be read: ${e.message || e}`, path); continue; }
      const why = await damage(path, bytes);
      if (why) { bad++; add('problem', 'Files', `Damaged: ${why}.`, path); }
      if (path.endsWith('.jsonl') && !why) {
        jsonl++;
        const text = dec.decode(bytes);
        const ls = text.split('\n').filter(l => l.trim());
        out.lines += ls.length;
        chained += ls.filter(l => l.includes('"prev"')).length;
      }
    }
    if (!bad) add('good', 'Files', `All ${files.size} files read well: ${jsonl} day files with ${out.lines} entries${chained ? ` (${chained} chained and unchanged)` : ''}.`);

    // The platform's own view (this share only): the library loads cleanly, someone can sign in as an admin.
    if (live) {
      try {
        const rep = FP.defs && FP.defs.report && FP.defs.report();
        if (rep) {
          (rep.problems || []).slice(0, 20).forEach(p => add('warn', 'Library', `${p.kind || ''} ${p.id || ''}: ${p.message}`.trim()));
          (rep.warnings || []).slice(0, 20).forEach(p => add('warn', 'Library', typeof p === 'string' ? p : `${p.kind || ''} ${p.id || ''}: ${p.message}`.trim()));
          if (!(rep.problems || []).length && !(rep.warnings || []).length) add('good', 'Library', 'The forms, structures and functions loaded without problems.');
        }
      } catch (_) { /* the library part is best effort */ }
      try {
        const us = await FP.users.list();
        if (!us.length) add('warn', 'People', 'No people yet: the first admin is made when a terminal first opens.');
        else if (!us.some(u => u.active && (u.roles || []).includes('admin'))) add('problem', 'People', 'There is no active admin: nobody can change settings or restore. Restore from a backup, or ask for help.');
        else add('good', 'People', `${us.filter(u => u.active).length} active people, at least one admin.`);
      } catch (e) { add('problem', 'People', `The people could not be read: ${e.message || e}`); }
      // Clocks: each terminal's last measurement against the host (fp-clock.js); one warning per terminal more than a minute off.
      try {
        if (FP.clock && FP.clock.state().enabled) {
          const list = await FP.clock.terminals();
          const offs = list.filter(x => x.off);
          offs.forEach(x => { const m = Math.max(1, Math.round(Math.abs(x.ownVsHostMs) / 60000)); add('warn', 'Clock', `${FP.identity && FP.identity.label ? FP.identity.label(x.terminalId) : x.terminalId}'s own clock is ${m} min ${x.ownVsHostMs > 0 ? 'fast' : 'slow'}; host time is being used (see Admin > Speed).`); });
          if (list.length && !offs.length) add('good', 'Clock', `All ${list.length} terminal clocks measured are within a minute of the host.`);
        }
      } catch (_) { /* the clock part is best effort */ }
    }

    items.forEach(i => { out.counts[i.level]++; });
    out.worst = out.counts.problem ? 'problem' : out.counts.warn ? 'warn' : 'good';
    if (live) {
      // A small report beside the data, so the last result can be shown without checking again.
      try { await FP.files.writeJson([REPORTS], 'last-check.json', { at: out.at, files: out.files, counts: out.counts, worst: out.worst, items: items.filter(i => i.level !== 'good').slice(0, 100) }); } catch (_) { /* best effort */ }
    }
    return out;
  }

  /* ---------- Comparing a backup with the share ---------- */
  const same = (a, b) => { if (a.length !== b.length) return false; for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) return false; return true; };
  const newestDay = paths => paths.reduce((m, p) => { const d = DAY_RE.exec(p); return d && d[1] > m ? d[1] : m; }, '');

  async function compare(src, opts) {
    opts = opts || {};
    if (!FP.folder.handle) throw new Error('No data folder connected.');
    const live = await fromDir(FP.folder.handle, skipTop);
    const out = { backup: src.name, onlyBackup: [], onlyLive: [], differ: [], damaged: [], same: 0, bytes: 0 };
    let n = 0;
    for (const [p, f] of src.files) {
      out.bytes += f.size;
      if (opts.progress && ++n % 25 === 0) opts.progress(n, src.files.size);
      const l = live.get(p);
      if (!l) { out.onlyBackup.push(p); continue; }
      const [a, b] = await Promise.all([f.read(), l.read()]);
      if (same(a, b)) { out.same++; continue; }
      // A release's files never change once installed: one that differs from the backup's copy of the same release is damaged.
      const why = /^runtime\/\d+\.\d+\.\d+\//.test(p) ? 'it is not the same as the backup\'s copy of this release' : await damage(p, b);
      out.differ.push(p);
      if (why) out.damaged.push({ path: p, why });
    }
    for (const p of live.keys()) if (!src.files.has(p)) out.onlyLive.push(p);
    out.newestBackup = newestDay(Array.from(src.files.keys()));
    out.newestLive = newestDay(Array.from(live.keys()));
    return out;
  }

  /* ---------- Restoring ---------- */
  async function writeTo(rootDir, path, bytes) {
    const parts = path.split('/'); const name = parts.pop();
    let d = rootDir;
    for (const p of parts) d = await d.getDirectoryHandle(p, { create: true });
    const fh = await d.getFileHandle(name, { create: true });
    for (let i = 0; ; i++) {
      try { const w = await fh.createWritable(); await w.write(bytes); await w.close(); return; }
      catch (e) { if (i >= 3) throw e; await new Promise(r => setTimeout(r, 200 * (i + 1))); }
    }
  }
  async function readFrom(rootDir, path) {
    let d = rootDir; const parts = path.split('/'); const name = parts.pop();
    for (const p of parts) d = await d.getDirectoryHandle(p);
    return readBytes(await d.getFileHandle(name));
  }

  /* mode 'gaps':    copy what is missing, and replace only the files that are damaged. A good file is never replaced.
   * mode 'replace': copy what is missing and replace every file that differs (entries saved after the backup in those files are lost).
   * mode 'new':     copy everything into an empty folder (opts.target); the live share is not touched.
   * Before any live file is overwritten, its current copy goes to _before-restore-<time>/. */
  async function restore(src, opts) {
    opts = opts || {};
    if (!(await FP.users.can('admin'))) throw new Error('Only an admin can restore from a backup.');
    const mode = opts.mode;
    if (!['gaps', 'replace', 'new'].includes(mode)) throw new Error('Choose how to restore.');
    const root = FP.folder.handle;
    if (!root) throw new Error('No data folder connected.');
    const t = stamp();
    let toRoot = root;
    if (mode === 'new') {
      if (!opts.target) throw new Error('Choose the empty folder to restore into.');
      if (opts.target === root || (opts.target.isSameEntry && await opts.target.isSameEntry(root))) throw new Error('That is the data folder itself. Choose a different, empty folder.');
      let any = false;
      for await (const _ of opts.target.entries()) { any = true; break; }
      if (any) throw new Error('That folder is not empty. Choose a new, empty folder.');
      toRoot = opts.target;
    } else {
      const st = FP.outbox && FP.outbox.status ? FP.outbox.status() : { pending: 0 };
      if (st.pending > 0) throw new Error(`${st.pending} record${st.pending === 1 ? ' is' : 's are'} still waiting to save on this computer. Let them save first (the dot in the bar), then restore.`);
    }
    const plan = opts.plan || await compare(src);
    let copy;
    if (mode === 'new') copy = Array.from(src.files.keys());
    else if (mode === 'gaps') copy = plan.onlyBackup.concat(plan.damaged.map(d => d.path));
    else copy = plan.onlyBackup.concat(plan.differ);
    const overwrite = new Set(mode === 'new' ? [] : plan.differ.filter(p => copy.includes(p)));
    const report = { at: new Date().toISOString(), by: null, mode, backup: src.name, copied: 0, replaced: 0, keptAside: 0, asideFolder: null, leftAlone: mode === 'new' ? 0 : plan.onlyLive.length, newestBackup: plan.newestBackup, newestLive: plan.newestLive, problems: [] };
    try { const me = await FP.users.current(); report.by = me ? me.name : null; } catch (_) { /* name only */ }
    let n = 0;
    for (const p of copy) {
      if (opts.progress) opts.progress(++n, copy.length, p);
      const bytes = await src.files.get(p).read();
      if (overwrite.has(p)) {
        const old = await readFrom(root, p);
        await writeTo(root, `_before-restore-${t}/${p}`, old);
        report.keptAside++; report.asideFolder = `_before-restore-${t}`;
      }
      await writeTo(toRoot, p, bytes);
      if (!same(await readFrom(toRoot, p), bytes)) report.problems.push(`${p} was written but does not read back the same.`);
      if (overwrite.has(p)) report.replaced++; else report.copied++;
    }
    report.verified = !report.problems.length;
    try { await writeTo(toRoot, `${REPORTS}/restore-${t}.json`, enc.encode(JSON.stringify(report, null, 2))); } catch (_) { /* the report is best effort */ }
    if (mode !== 'new') {
      // This computer's copies of people, sites and definitions are from before.
      for (const k of ['defsCache', 'sitesCache']) await FP.kv.del(k).catch(() => {});
      if (FP.current && FP.current.clearCache) FP.current.clearCache();
      if (FP.defs && FP.defs.load) await FP.defs.load().catch(() => {});
      if (FP.users && FP.users.refresh) await FP.users.refresh().catch(() => {});
    }
    return report;
  }

  FP.health = { check, fromDir: sourceFromDir, fromZip: sourceFromZip, compare, restore, damage };

  /* Registered last, so a module that failed partway never reports as loaded. */
  (window.FP.modules = window.FP.modules || {})['fp-health'] = '0.74.0';
})();
