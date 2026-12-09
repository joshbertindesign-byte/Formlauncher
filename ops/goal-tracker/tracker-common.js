const FPT = (function () {
  const fmt = n => Math.round(n).toLocaleString('en-US');
  const esc = s => String(s == null ? '' : s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
  const SW = { white: '#ffffff', w: '#ffffff', almond: '#eadfc8', a: '#eadfc8', bronze: '#6b4f3a', black: '#1c1c1c', bl: '#1c1c1c', 'desert sand': '#d4b88a', ds: '#d4b88a', clay: '#b86a4f', gray: '#8b9097', grey: '#8b9097', gry: '#8b9097' };
  const swatch = c => SW[String(c || '').toLowerCase()] || '#c9d1db';
  const sw = c => '<span class="sw" style="background:' + swatch(c) + '"></span>';
  const cls = p => p >= 100 ? 'met' : (p >= 70 ? 'on' : 'behind');
  const label = p => p >= 100 ? 'Goal met' : (p >= 70 ? 'On track' : 'Behind');
  // header + "data is old" watchdog: the page is rebuilt by the host script, so an old build means the feed has stopped
  let cur = null;
  function header(D) {
    const first = !cur; cur = D;
    document.getElementById('title').textContent = D.title;
    document.getElementById('sub').textContent = D.sub;
    document.getElementById('last').textContent = D.lastBooked ? 'Last rack booked ' + D.lastBooked : 'No racks booked in this period';
    document.getElementById('gen').textContent = 'Updated ' + D.generated;
    if (D.sample) document.getElementById('pill').style.display = 'inline-block';
    const el = document.getElementById('stale');
    const check = () => {
      const mins = (Date.now() - cur.generatedEpoch) / 60000;
      if (cur.erpDown) {   // the feed is running but failed its last cycle: say why, and that these are the last good numbers
        const t = String(cur.erpDown.since).replace('T', ' ').slice(11, 16);
        el.style.display = 'block'; el.className = 'bad';
        el.textContent = cur.erpDown.reason + ' since ' + t + '. These numbers are the last good ones, from ' + String(cur.generated).replace(/^.*, /, '').replace(/:\d\d /, ' ') + ' (' + (mins < 2 ? 'under 2 minutes' : Math.round(mins) + ' minutes') + ' old). They will update by themselves when it is back.';
      }
      else if (mins > 1) { el.style.display = 'block'; el.className = mins > 3 ? 'bad' : ''; el.textContent = 'These numbers are ' + (mins < 2 ? 'over a minute' : Math.round(mins) + ' minutes') + ' old. The ERP feed on the host PC may have stopped.'; }
      else el.style.display = 'none';
    };
    check(); if (first) setInterval(check, 15000);
  }
  // silent refresh: the host also writes <page>-data.js (window.__FPT_NEXT = the same data the page was built with). Every 10 s the page loads it,
  // and if the numbers changed it redraws IN PLACE (nothing is reloaded, so open lists, typing, scroll and focus stay as they are).
  // A newly deployed page (tplVer differs), a new day, or a data file that cannot be read, falls back to one ordinary reload.
  const loadedDay = new Date().toDateString();
  function soft(file, getD, apply, canRun) {
    let fails = 0, sig = null; const strip = (k, v) => (k === 'generated' || k === 'generatedEpoch') ? undefined : v;
    const take = nd => {   // one fresh copy of the data arrived, from either source below
      const D = getD(); if (nd.tplVer !== D.tplVer || new Date().toDateString() !== loadedDay) { location.reload(); return; }
      const ns = JSON.stringify(nd, strip); if (sig === null) sig = JSON.stringify(D, strip);
      header(nd);   // the "Updated ..." time and the old-data warning follow every cycle
      if (ns !== sig) { sig = ns; apply(nd); }
    };
    if (window.FP_SOFT) {   // cloud screen: the loader page (screen.html) supplies the data through a change-only fetch; nothing is loaded as a script file
      setInterval(async () => {
        if (canRun && !canRun()) return;
        try { const nd = await window.FP_SOFT(file); fails = 0; if (nd) take(nd); } catch (_) { if (++fails >= 30) location.reload(); }
      }, 10000);
      return;
    }
    setInterval(() => {
      if (canRun && !canRun()) return;
      const s = document.createElement('script'); s.src = file + '?t=' + Date.now();
      s.onload = () => { s.remove(); const nd = window.__FPT_NEXT; window.__FPT_NEXT = null; fails = 0; if (!nd) return; take(nd); };
      s.onerror = () => { s.remove(); if (++fails >= 6) location.reload(); };
      document.head.appendChild(s);
    }, 10000);
  }  function animateBars() { setTimeout(() => document.querySelectorAll('.fill').forEach(f => f.style.width = f.dataset.w + '%'), 120); }
  return { fmt, esc, swatch, sw, cls, label, header, soft, animateBars };
})();
// bar code scanner (badge cards from operator-tags.html): a badge scans as FP + the ID, typed like a keyboard in a quick burst, ending in Enter.
// The page defines window.onBadgeScan(id); text the scan typed into a box is taken back out.
(function () {
  let buf = '', last = 0, el = null, val = '';
  window.addEventListener('keydown', e => {
    if (e.ctrlKey || e.altKey || e.metaKey) return; const now = Date.now();
    if (e.key === 'Enter') { const code = buf; buf = ''; if (code.length >= 4 && /^FP./.test(code) && now - last < 120 && window.onBadgeScan) { e.preventDefault(); e.stopPropagation(); if (el && 'value' in el) el.value = val; window.onBadgeScan(code.slice(2)); } return; }
    if (e.key.length !== 1) return;
    if (now - last > 120) { buf = ''; el = document.activeElement; val = el && 'value' in el ? el.value : ''; }
    buf += e.key; last = now;
  }, true);
})();
// full screen button on every tracker page (Goal Tracker, Weekly Schedule): small, bottom left, press again (or Esc) to leave
(function () {
  try {
    if (!document.documentElement.requestFullscreen) return;
    const b = document.createElement('button'); b.id = 'fsBtn'; b.textContent = '⛶'; b.title = 'Full screen';
    b.style.cssText = 'position:fixed;bottom:4px;left:4px;z-index:99999;opacity:.35;border:0;border-radius:8px;background:rgba(11,34,58,.85);color:#fff;font:16px/1 Segoe UI,Arial,sans-serif;padding:6px 9px;cursor:pointer';
    b.onmouseenter = () => b.style.opacity = 1; b.onmouseleave = () => b.style.opacity = .35;
    b.onclick = () => { if (document.fullscreenElement) document.exitFullscreen(); else document.documentElement.requestFullscreen().catch(() => { }); };
    const pr = document.createElement('style'); pr.textContent = '@media print{#fsBtn{display:none}}'; document.head.appendChild(pr);
    document.body.appendChild(b);
  } catch (_) { }
})();
// a terminal set up through the Needs Suite (needs-suite.html) gets small tabs in the top corner: one per use it was set up for, and a reset
(function () {
  try {
    const rec = JSON.parse(localStorage.getItem('fpt-suite') || 'null'); if (!rec) return;
    const PG = { planner: ['enter-needs.html', 'Needs form'], tracker: ['tracker-goals.html', 'Goal Tracker'], tv: ['tracker-schedule.html', 'Schedule'], shift: ['shift-sheet.html', 'Shift sheet'] };
    const uses = (rec.uses || (rec.use ? [{ use: rec.use }] : [])).filter(x => PG[x.use]), here = location.pathname.split('/').pop().toLowerCase();
    const st = document.createElement('style'); st.textContent = '#suiteChip{position:fixed;top:2px;right:6px;z-index:99999;display:flex;gap:2px;font:11px/14px Segoe UI,Arial,sans-serif;opacity:.5}#suiteChip:hover{opacity:1}#suiteChip a,#suiteChip span{padding:0 8px;border-radius:8px;background:rgba(11,34,58,.8);color:#fff;text-decoration:none;cursor:pointer}#suiteChip span.on{background:rgba(31,122,61,.9);cursor:default}@media print{#suiteChip{display:none}}';
    document.head.appendChild(st);
    const box = document.createElement('div'); box.id = 'suiteChip';
    if (uses.length > 1) uses.forEach(x => { const p = PG[x.use]; if (p[0] === here) { const s = document.createElement('span'); s.className = 'on'; s.textContent = p[1]; box.appendChild(s); } else { const a = document.createElement('a'); a.href = 'needs-suite.html?go=' + x.use; a.textContent = p[1]; box.appendChild(a); } });
    const r = document.createElement('a'); r.href = 'needs-suite.html?reset=1'; r.textContent = '\u21BA'; r.title = 'Needs Suite: forget what this terminal is used for and choose again';
    r.addEventListener('click', e => { if (!confirm('Reset what this terminal is used for? You will choose again.')) e.preventDefault(); });
    box.appendChild(r); document.body.appendChild(box);
  } catch (_) { }
})();
