// Measured coverage for the regression (off unless FP_COVERAGE=1; see docs/TESTING.md, "Which tests run").
// attach(browser) hooks the browser, so every page a test makes (first page, newContext/newPage, popups) is measured
// without the test changing. It uses V8's precise coverage over the DevTools protocol (the same data as Playwright's
// page.coverage) and polls it, because a page the app closes by itself (window.close) cannot be asked at the end.
// Result: out/cov/<test>.json = { test, files: { "fp-x.js": [ { name, line }, ... ] } }: the functions that ran at least once.
const fs = require('fs'); const path = require('path');
const KERNEL = path.resolve(__dirname, '../../..');
const OUT = path.resolve(__dirname, '../out/cov');
const POLL_MS = 1500;
const texts = {};
function kernelText(file) {
  if (!(file in texts)) {
    try { texts[file] = fs.readFileSync(path.join(KERNEL, file), 'utf8'); } catch (_) { texts[file] = null; }
    // base.js serves fp-core.js with this one replacement; offsets must be read against the served text.
    if (file === 'fp-core.js' && texts[file]) texts[file] = texts[file].replace('FP.kv = {', 'FP.kv = window.__memkv || {');
  }
  return texts[file];
}
function lineTable(text) { const t = [0]; for (let i = 0; i < text.length; i++) if (text.charCodeAt(i) === 10) t.push(i + 1); return t; }
function lineAt(tab, off) { let lo = 0, hi = tab.length - 1; while (lo < hi) { const m = (lo + hi + 1) >> 1; if (tab[m] <= off) lo = m; else hi = m - 1; } return lo + 1; }

module.exports = function attach(browser) {
  const found = {};               // file -> Map("name|line" -> { name, line })
  const sessions = new Set();     // { page, cdp, dead }
  const seen = new WeakSet();
  const name = path.basename(process.argv[1] || 'test', '.js');
  let timer = null, finished = false;

  const record = res => {
    for (const s of res.result || []) {
      const m = /\/(fp-[\w.-]+\.js|boot\.js)(?:\?|$)/.exec(s.url || '');
      if (!m || !/^file:/.test(s.url)) continue;
      const file = m[1], text = kernelText(file);
      if (!text) continue;
      const tab = lineTable(text);
      const set = found[file] || (found[file] = new Map());
      for (const f of s.functions) {
        const r = f.ranges[0];
        if (!r || r.count <= 0) continue;
        if (r.startOffset === 0 && r.endOffset >= text.length - 1) continue;   // the script's own top level
        const line = lineAt(tab, r.startOffset);
        const fname = f.functionName || '(anonymous@' + line + ')';
        set.set(fname + '|' + line, { name: fname, line });
      }
    }
  };
  const take = async s => {
    if (s.dead) return;
    try { record(await s.cdp.send('Profiler.takePreciseCoverage')); } catch (_) { s.dead = true; }
  };
  const track = page => {
    if (!page || seen.has(page)) return; seen.add(page);
    const s = { page, cdp: null, dead: false };
    sessions.add(s);
    s.ready = (async () => {
      try {
        s.cdp = await page.context().newCDPSession(page);
        await s.cdp.send('Profiler.enable');
        await s.cdp.send('Profiler.startPreciseCoverage', { callCount: true, detailed: true });
      } catch (_) { s.dead = true; }
    })();
    page.on('close', () => { s.dead = true; });
    const close = page.close.bind(page);
    page.close = async (...a) => { await s.ready; await take(s); return close(...a); };
    return s;
  };
  const trackContext = ctx => {
    ctx.pages().forEach(track);
    ctx.on('page', track);
  };
  const write = () => {
    const files = {};
    for (const [f, set] of Object.entries(found)) files[f] = [...set.values()].sort((a, b) => a.line - b.line);
    try { fs.mkdirSync(OUT, { recursive: true }); fs.writeFileSync(path.join(OUT, name + '.json'), JSON.stringify({ test: name, files })); } catch (_) { /* nothing to do */ }
  };
  const flush = async () => {
    for (const s of [...sessions]) { await s.ready; await take(s); }
    write();
  };

  browser.contexts().forEach(trackContext);
  const nc = browser.newContext.bind(browser);
  browser.newContext = async (...a) => { const c = await nc(...a); trackContext(c); return c; };
  const np = browser.newPage.bind(browser);
  browser.newPage = async (...a) => { const p = await np(...a); trackContext(p.context()); const s = track(p); if (s) await s.ready; return p; };
  const close = browser.close.bind(browser);
  browser.close = async (...a) => { if (!finished) { finished = true; clearInterval(timer); await flush().catch(() => {}); } return close(...a); };
  timer = setInterval(() => { Promise.all([...sessions].map(async s => { await s.ready; await take(s); })).catch(() => {}); }, POLL_MS);
  timer.unref();
  const onExit = () => write();   // synchronous: whatever was collected so far (a test that ends by process.exit)
  process.on('exit', onExit);
  process.on('beforeExit', onExit);
  return { flush };
};
