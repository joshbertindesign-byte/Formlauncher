/* Form Platform: reports (0.74, roadmap: reports, build step 1: the definition, the run record, view and print)
 * Load after fp-email.js (fp-defs checks and loads report definitions through this file, when it loads them).
 *
 * A report is a library definition (kind 'report'): versioned, published, retired, carried in packs.
 *
 *   { title, note, sites: ['all'] (like every definition), params: [{ name, label, type: 'week'|'date'|'text'|'number', default }],
 *     sections: [ { kind: 'form', form, title }                                      a read-only display form or board, shown as it is
 *               | { kind: 'table', title, structure, source: 'items'|'entries',
 *                   window: { period: 'week'|'days'|'all', field, param, days },       which items or entries: by a date field
 *                   filter, group, columns: [{ label, field | formula, total, decimals }],
 *                   sort: { by, dir }, limit } ],
 *     recipients, schedule, channels }                                               kept for the email and PDF channels (later); only shape-checked now
 *
 * A table section is small and fixed: no free query language. Anything it can't say is built as a display form.
 * Every run of a report is an entry of the built-in structure report-runs (report and version, parameters, caller, outcome, a key).
 *
 *   FP.reports.check(def)                  problems (a list of plain sentences)
 *   FP.reports.list()                      the published, active reports
 *   FP.reports.resolveParams(def, given)   the report's parameters with defaults worked out, or throws a plain sentence
 *   FP.reports.run(id, params, opts)       { report, params, key, at, sections: [...] }  opts: { caller, record: true, once: false, version }
 *   FP.reports.render(result, host)        fills host with the report as a page (tables, display forms)
 *   FP.reports.print(result)               prints the rendered report on its own page
 *   FP.reports.runs(limit)                 the last runs, newest first
 */
(function () {
  'use strict';

  const FP = window.FP;
  if (!FP || !FP.current || !FP.entry || !FP.users || !FP.fn || !FP.structures) throw new Error('Load fp-email.js before fp-reports.js');

  const STRUCTURE = 'report-runs';
  FP.structures.define({ id: STRUCTURE, version: 1, containers: {} });

  const NAME_RE = /^[a-z][A-Za-z0-9]{0,23}$/;
  const PARAM_TYPES = ['week', 'date', 'text', 'number'];
  const PERIODS = ['week', 'days', 'all'];
  const TOTALS = ['sum', 'count', 'avg', 'min', 'max'];
  const MAX_SECTIONS = 20, MAX_COLUMNS = 20, MAX_ROWS = 500;
  const pad = n => String(n).padStart(2, '0');
  const ymd = d => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
  const parseYmd = s => { const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(s)); if (!m) return null; const d = new Date(+m[1], +m[2] - 1, +m[3]); return d.getMonth() === +m[2] - 1 ? d : null; };
  const monday = d => { const x = new Date(d.getFullYear(), d.getMonth(), d.getDate()); x.setDate(x.getDate() - ((x.getDay() + 6) % 7)); return x; };
  const addDays = (d, n) => { const x = new Date(d.getFullYear(), d.getMonth(), d.getDate()); x.setDate(x.getDate() + n); return x; };

  /* ---------- Checking a definition ---------- */
  function formulaProblem(label, f, p) {
    if (typeof f !== 'string' || !f.trim()) { p.push(`${label}: a formula is needed`); return; }
    const s = FP.fn.syntax(f);
    if (s.error) p.push(`${label}: ${s.error}`);
  }
  function check(d) {
    const p = [];
    if (!d || typeof d !== 'object') return ['A report is an object.'];
    if (d.title != null && (typeof d.title !== 'string' || !d.title.trim() || d.title.length > 80)) p.push('title must be text, at most 80 long');
    if (d.note != null && typeof d.note !== 'string') p.push('note must be text');
    const names = new Set();
    if (d.params != null && !Array.isArray(d.params)) p.push('params must be a list');
    (Array.isArray(d.params) ? d.params : []).forEach((x, i) => {
      if (!x || typeof x !== 'object') { p.push(`Parameter ${i + 1}: needs settings`); return; }
      if (!NAME_RE.test(x.name || '')) p.push(`Parameter ${i + 1}: a name uses letters and digits, starts with a lower-case letter, at most 24 long`);
      else if (names.has(x.name)) p.push(`Parameter ${x.name} is listed twice`); else names.add(x.name);
      if (!PARAM_TYPES.includes(x.type)) p.push(`Parameter ${x.name || i + 1}: type must be one of ${PARAM_TYPES.join(', ')}`);
      if (x.default != null && x.type === 'week' && !['thisWeek', 'lastWeek'].includes(x.default) && !parseYmd(x.default)) p.push(`Parameter ${x.name}: a week default is thisWeek, lastWeek or a date`);
      if (x.default != null && x.type === 'date' && !['today', 'yesterday'].includes(x.default) && !parseYmd(x.default)) p.push(`Parameter ${x.name}: a date default is today, yesterday or a date`);
    });
    if (!Array.isArray(d.sections) || !d.sections.length) p.push('A report needs at least one section');
    else if (d.sections.length > MAX_SECTIONS) p.push(`At most ${MAX_SECTIONS} sections`);
    (Array.isArray(d.sections) ? d.sections : []).forEach((s, i) => {
      const at = `Section ${i + 1}${s && s.title ? ` (${s.title})` : ''}`;
      if (!s || typeof s !== 'object') { p.push(`${at}: needs settings`); return; }
      if (s.title != null && (typeof s.title !== 'string' || s.title.length > 80)) p.push(`${at}: title must be text, at most 80 long`);
      if (s.kind === 'form') {
        if (typeof s.form !== 'string' || !s.form) p.push(`${at}: choose the form it shows`);
        return;
      }
      if (s.kind !== 'table') { p.push(`${at}: kind must be form or table`); return; }
      if (typeof s.structure !== 'string' || !s.structure) p.push(`${at}: choose the structure it reads`);
      if (s.source != null && !['items', 'entries'].includes(s.source)) p.push(`${at}: source must be items or entries`);
      if (s.window != null) {
        const w = s.window;
        if (!w || typeof w !== 'object') p.push(`${at}: window needs settings`);
        else {
          if (!PERIODS.includes(w.period)) p.push(`${at}: window period must be one of ${PERIODS.join(', ')}`);
          if (w.period === 'days' && !(Number.isInteger(w.days) && w.days >= 1 && w.days <= 3650)) p.push(`${at}: window days must be a whole number from 1 to 3650`);
          if (w.period === 'week' && w.param != null && !names.has(w.param)) p.push(`${at}: window names the parameter ${w.param}, which the report does not have`);
          if (w.field != null && typeof w.field !== 'string') p.push(`${at}: window field must be a name`);
        }
      }
      if (s.filter != null) formulaProblem(`${at}: filter`, s.filter, p);
      if (s.group != null && (typeof s.group !== 'string' || !s.group)) p.push(`${at}: group must be a field name`);
      if (!Array.isArray(s.columns) || !s.columns.length) p.push(`${at}: add at least one column`);
      else if (s.columns.length > MAX_COLUMNS) p.push(`${at}: at most ${MAX_COLUMNS} columns`);
      (Array.isArray(s.columns) ? s.columns : []).forEach((c, j) => {
        const cn = `${at}, column ${j + 1}`;
        if (!c || typeof c !== 'object') { p.push(`${cn}: needs settings`); return; }
        if (typeof c.label !== 'string' || !c.label.trim()) p.push(`${cn}: needs a label`);
        if ((c.field == null) === (c.formula == null)) p.push(`${cn}: give a field or a formula, not both`);
        if (c.formula != null) formulaProblem(`${cn}: formula`, c.formula, p);
        if (c.total != null && !TOTALS.includes(c.total)) p.push(`${cn}: total must be one of ${TOTALS.join(', ')}`);
        if (c.decimals != null && !(Number.isInteger(c.decimals) && c.decimals >= 0 && c.decimals <= 6)) p.push(`${cn}: decimals is a whole number from 0 to 6`);
      });
      if (s.sort != null && (!s.sort || typeof s.sort !== 'object' || !(Number.isInteger(s.sort.by) || typeof s.sort.by === 'string') || (s.sort.dir != null && !['asc', 'desc'].includes(s.sort.dir)))) p.push(`${at}: sort is { by: a column label or number, dir: asc or desc }`);
      if (s.limit != null && !(Number.isInteger(s.limit) && s.limit >= 1 && s.limit <= MAX_ROWS)) p.push(`${at}: limit is a whole number from 1 to ${MAX_ROWS}`);
    });
    // Kept for the email and PDF channels and the schedule: only their shape is checked now.
    ['recipients', 'schedule', 'channels'].forEach(k => { if (d[k] != null && (typeof d[k] !== 'object' || Array.isArray(d[k]) && k !== 'recipients')) p.push(`${k} must be an object${k === 'recipients' ? ' or a list' : ''}`); });
    return p;
  }

  /* ---------- Parameters ---------- */
  function resolveParams(def, given) {
    given = given || {};
    const out = {};
    const now = new Date();
    (def.params || []).forEach(x => {
      let v = given[x.name] != null && given[x.name] !== '' ? given[x.name] : x.default;
      if (x.type === 'week') {
        if (v === 'thisWeek') v = ymd(monday(now)); else if (v === 'lastWeek') v = ymd(addDays(monday(now), -7));
        const d = parseYmd(v);
        if (!d) throw new Error(`${x.label || x.name}: choose a week (a date in it).`);
        out[x.name] = ymd(monday(d));
      } else if (x.type === 'date') {
        if (v === 'today') v = ymd(now); else if (v === 'yesterday') v = ymd(addDays(now, -1));
        if (!parseYmd(v)) throw new Error(`${x.label || x.name}: choose a date.`);
        out[x.name] = String(v);
      } else if (x.type === 'number') {
        const n = Number(v);
        if (v == null || v === '' || !isFinite(n)) throw new Error(`${x.label || x.name}: enter a number.`);
        out[x.name] = n;
      } else out[x.name] = v == null ? '' : String(v).slice(0, 200);
    });
    return out;
  }
  const keyOf = (id, params) => `${id}:${Object.keys(params).sort().map(k => `${k}=${params[k]}`).join(',')}`.slice(0, 200);

  /* ---------- Running ---------- */
  const textOf = v => {
    if (v == null) return '';
    if (FP.fn.isNoData && FP.fn.isNoData(v)) return '';
    if (typeof v === 'object' && v.__fp) { const d = FP.fn.describe ? FP.fn.describe(v) : null; return d ? d.text : ''; }
    if (v instanceof Date) return ymd(v);
    if (Array.isArray(v)) return v.join(', ');
    if (typeof v === 'boolean') return v ? 'Yes' : 'No';
    if (typeof v === 'object') return JSON.stringify(v);
    return String(v);
  };
  const numOf = v => { const n = typeof v === 'number' ? v : (typeof v === 'string' && v.trim() !== '' ? Number(v) : NaN); return isFinite(n) ? n : null; };
  function aggregate(kind, vals) {
    const nums = vals.map(numOf).filter(n => n != null);
    if (kind === 'count') return vals.filter(v => v != null && v !== '').length;
    if (!nums.length) return null;
    if (kind === 'sum') return nums.reduce((a, b) => a + b, 0);
    if (kind === 'avg') return nums.reduce((a, b) => a + b, 0) / nums.length;
    if (kind === 'min') return Math.min(...nums);
    return Math.max(...nums);
  }
  const shown = (v, c) => {
    const n = typeof v === 'number' ? v : null;
    if (n != null) { const dec = c && c.decimals != null ? c.decimals : (Number.isInteger(n) ? 0 : 2); return n.toLocaleString(undefined, { minimumFractionDigits: dec, maximumFractionDigits: dec }); }
    return textOf(v);
  };

  async function tableSection(s, params) {
    if (!FP.structures.has(s.structure) && !(FP.structures.isRetired && FP.structures.isRetired(s.structure))) throw new Error(`There is no structure ${s.structure}.`);
    const data = await FP.current.load(s.structure, { fresh: true });
    const entries = s.source === 'entries';
    let recs = entries
      ? (data.rows || []).filter(e => !e.corrects).map(e => Object.assign({ id: e.item && e.item.id, entry: e.entry, writtenAt: e.writtenAt, userId: e.userId, terminalId: e.terminalId }, e.values))
      : Array.from(data.items.values()).map(it => Object.assign({ id: it.id, status: it.status, firstAt: it.firstAt, lastAt: it.lastAt, entryCount: it.entryCount }, it.values));
    // The window: by a date field (default: when the item was last saved, or the entry was written).
    const w = s.window;
    let note = '';
    if (w && w.period !== 'all') {
      let from, to;
      if (w.period === 'week') {
        const pname = w.param || (Object.keys(params)[0]);
        const wk = parseYmd(params[pname]);
        if (!wk) throw new Error(`${s.title || s.structure}: the report has no week to read.`);
        from = monday(wk); to = addDays(from, 7); note = `week of ${ymd(from)}`;
      } else { to = new Date(); from = new Date(to.getTime() - w.days * 86400000); note = `last ${w.days} day${w.days === 1 ? '' : 's'}`; }
      const field = w.field || (entries ? 'writtenAt' : 'lastAt');
      recs = recs.filter(r => { const t = Date.parse(r[field]); return isFinite(t) && t >= from.getTime() && t < to.getTime(); });
    }
    if (s.filter) {
      const f = s.filter;
      recs = recs.filter(r => FP.fn.evaluate(f, r, {}) === true);
    }
    const cols = s.columns;
    const val = (r, c) => (c.formula != null ? FP.fn.evaluate(c.formula, r, {}) : r[c.field]);
    let head, rows, totals = null;
    if (s.group) {
      const groups = new Map();
      recs.forEach(r => { const g = textOf(r[s.group]); if (!groups.has(g)) groups.set(g, []); groups.get(g).push(r); });
      head = [s.group].concat(cols.map(c => c.label));
      rows = Array.from(groups.entries()).map(([g, list]) => [g].concat(cols.map(c => {
        const vals = list.map(r => val(r, c));
        return c.total ? aggregate(c.total, vals) : (c.formula == null && c.field === s.group ? g : aggregate('sum', vals));
      })));
    } else {
      head = cols.map(c => c.label);
      rows = recs.map(r => cols.map(c => val(r, c)));
      if (cols.some(c => c.total)) totals = cols.map((c, i) => (c.total ? aggregate(c.total, rows.map(r => r[i])) : null));
    }
    if (s.sort) {
      const by = Number.isInteger(s.sort.by) ? s.sort.by : head.indexOf(s.sort.by);
      if (by >= 0) {
        const dir = s.sort.dir === 'desc' ? -1 : 1;
        rows.sort((a, b) => {
          const x = a[by], y = b[by], nx = numOf(x), ny = numOf(y);
          return dir * (nx != null && ny != null ? nx - ny : textOf(x).localeCompare(textOf(y), undefined, { numeric: true }));
        });
      }
    }
    const total = rows.length;
    const limit = s.limit || MAX_ROWS;
    if (rows.length > limit) rows = rows.slice(0, limit);
    const colFor = i => (s.group ? (i === 0 ? null : cols[i - 1]) : cols[i]);
    return {
      kind: 'table', title: s.title || s.structure, structure: s.structure, window: note, head, count: total, truncated: total > limit,
      rows: rows.map(r => r.map((v, i) => shown(v, colFor(i)))), totals: totals ? totals.map((v, i) => (v == null ? '' : shown(v, colFor(i)))) : null,
      numeric: head.map((_, i) => rows.length ? rows.every(r => numOf(r[i]) != null || r[i] == null || r[i] === '') && rows.some(r => numOf(r[i]) != null) : false),
    };
  }

  async function runs(limit) {
    const data = await FP.current.load(STRUCTURE, { fresh: true });
    return Array.from(data.items.values()).map(it => Object.assign({ runId: it.id, at: it.lastAt }, it.values))
      .sort((a, b) => String(b.at).localeCompare(String(a.at))).slice(0, limit || 50);
  }

  /* opts: { caller: { kind: 'admin'|'form'|'duty'|..., ref }, record: true, once: false, version }. Never throws for a section that fails: the section says why. */
  async function run(id, given, opts) {
    opts = opts || {};
    const doc = opts.doc || (opts.version != null && FP.defs.version ? await FP.defs.version('report', id, opts.version) : FP.defs.get('report', id));
    if (!doc) throw new Error(`There is no published report ${id}.`);
    if (doc.retired) throw new Error(`Report ${id} is retired.`);
    const def = doc.def;
    const params = resolveParams(def, given);
    const key = keyOf(id, params);
    if (opts.once) {
      const there = (await runs(200)).find(r => r.key === key && r.state === 'done');
      if (there) return { skipped: true, existing: there, key };
    }
    const result = { report: { id, version: doc.version, title: def.title || id, note: def.note || '' }, params, key, at: new Date().toISOString(), sections: [], problems: [] };
    for (const s of def.sections) {
      try {
        if (s.kind === 'form') {
          if (!FP.defs.get('form', s.form)) throw new Error(`There is no published form ${s.form}.`);
          result.sections.push({ kind: 'form', title: s.title || ((FP.defs.get('form', s.form).def || {}).title) || s.form, form: s.form });
        } else result.sections.push(await tableSection(s, params));
      } catch (e) {
        result.problems.push(`${s.title || s.structure || s.form || 'A section'}: ${e.message}`);
        result.sections.push({ kind: 'problem', title: s.title || s.structure || s.form || 'Section', message: e.message });
      }
    }
    if (opts.record !== false) {
      try {
        const runId = `RUN-${result.at.replace(/[-:.TZ]/g, '').slice(0, 14)}-${Math.random().toString(36).slice(2, 6).toUpperCase()}`;
        await FP.entry.record({ entry: `${STRUCTURE}.run`, item: { structure: STRUCTURE, id: runId }, form: { id: STRUCTURE, version: 1 },
          values: { reportId: id, version: doc.version, title: result.report.title, key, params, caller: opts.caller || { kind: 'admin' }, state: result.problems.length ? 'problems' : 'done', problems: result.problems, sections: result.sections.length, outputs: ['view'] } });
        FP.current.clearCache();
        result.runId = runId;
      } catch (e) { result.recordError = e.message; }
    }
    return result;
  }

  /* ---------- Showing ---------- */
  const el = (tag, cls, text) => { const x = document.createElement(tag); if (cls) x.className = cls; if (text != null) x.textContent = text; return x; };
  const CSS = `
  .fpr{font-family:var(--font-sans,system-ui,sans-serif);color:var(--fg);font-size:var(--fs-md,14px)}
  .fpr h2{font-size:var(--fs-lg,20px);margin:0 0 4px}.fpr h3{font-size:var(--fs-base,16px);margin:18px 0 6px}
  .fpr .fpr-meta{color:var(--muted);margin:0 0 8px}
  .fpr table{border-collapse:collapse;width:100%}.fpr th,.fpr td{border-bottom:1px solid var(--line);padding:5px 8px;text-align:left;vertical-align:top}
  .fpr th{font-weight:650;border-bottom:2px solid var(--line-2,var(--line))}.fpr td.num,.fpr th.num{text-align:right;font-variant-numeric:tabular-nums}
  .fpr tfoot td{font-weight:650;border-top:2px solid var(--line-2,var(--line));border-bottom:0}
  .fpr .fpr-empty,.fpr .fpr-bad{color:var(--muted);padding:6px 0}.fpr .fpr-bad{color:var(--bad)}
  .fpr .fpr-form{border:1px solid var(--line);border-radius:var(--r-lg,10px);padding:8px}
  @media print{body>*:not(#fpr-print){display:none!important}#fpr-print{display:block!important;position:static!important}.fpr .fpr-form{border:0;padding:0}}`;
  function injectCss() { if (document.getElementById('fpr-css')) return; const s = document.createElement('style'); s.id = 'fpr-css'; s.textContent = CSS; document.head.appendChild(s); }

  async function render(result, host) {
    injectCss();
    const root = el('div', 'fpr');
    root.appendChild(el('h2', null, result.report.title));
    const ps = Object.entries(result.params).map(([k, v]) => `${k}: ${v}`).join(' · ');
    root.appendChild(el('p', 'fpr-meta', `${ps ? ps + ' · ' : ''}made ${new Date(result.at).toLocaleString()}${result.report.note ? ' · ' + result.report.note : ''}`));
    for (const s of result.sections) {
      root.appendChild(el('h3', null, s.title));
      if (s.kind === 'problem') { root.appendChild(el('div', 'fpr-bad', `This section could not be made: ${s.message}`)); continue; }
      if (s.kind === 'form') {
        const box = el('div', 'fpr-form'); root.appendChild(box);
        try { await FP.forms.open(box, s.form, { preview: true }); } catch (e) { box.replaceChildren(el('div', 'fpr-bad', `The form could not be shown: ${e.message}`)); }
        continue;
      }
      if (s.window) root.appendChild(el('p', 'fpr-meta', `${s.structure} · ${s.window} · ${s.count} row${s.count === 1 ? '' : 's'}${s.truncated ? ' (the first ones are shown)' : ''}`));
      if (!s.rows.length) { root.appendChild(el('div', 'fpr-empty', 'Nothing in this period.')); continue; }
      const t = el('table'); const th = el('thead'); const hr = el('tr');
      s.head.forEach((h, i) => hr.appendChild(el('th', s.numeric[i] ? 'num' : '', h))); th.appendChild(hr); t.appendChild(th);
      const tb = el('tbody'); s.rows.forEach(r => { const tr = el('tr'); r.forEach((c, i) => tr.appendChild(el('td', s.numeric[i] ? 'num' : '', c))); tb.appendChild(tr); }); t.appendChild(tb);
      if (s.totals) { const tf = el('tfoot'); const tr = el('tr'); s.totals.forEach((c, i) => tr.appendChild(el('td', s.numeric[i] ? 'num' : '', i === 0 && !c ? 'Total' : c))); tf.appendChild(tr); t.appendChild(tf); }
      root.appendChild(t);
    }
    if (host) host.replaceChildren(root);
    return root;
  }

  async function print(result) {
    const area = document.createElement('div'); area.id = 'fpr-print'; area.style.display = 'none';
    document.body.appendChild(area);
    await render(result, area);
    // Printing always uses the day look, as everywhere else.
    const was = document.documentElement.dataset.theme;
    try { document.documentElement.dataset.theme = 'light'; window.print(); }
    finally { if (was == null) delete document.documentElement.dataset.theme; else document.documentElement.dataset.theme = was; area.remove(); }
  }

  const list = () => FP.defs.list('report').filter(d => !d.retired);

  FP.reports = { STRUCTURE, check, list, resolveParams, run, render, print, runs, keyOf };

  /* Registered last, so a module that failed partway never reports as loaded. */
  (window.FP.modules = window.FP.modules || {})['fp-reports'] = '0.73.1';
})();
