/* fp-lease.js - the badge-in lease (owner, 15 Dec 2026: several people share one terminal, each running a different line; everything a
 * person records must be theirs, for the audit trail).
 * A person scans their badge or types their ID; the page is then THEIRS until they press Done or nothing has been touched for the idle
 * time. Every touch or key renews it. When it runs out the page asks again, and the next person starts from their own scan.
 *   FpLease.next(state, ev, now, idleMs)  -> the new state { person, until }   (pure; tested in fp-lease.test.js)
 *       ev = { type: 'badge', person } | { type: 'touch' } | { type: 'done' } | { type: 'tick' }
 *   FpLease.by(person)                    -> { id, name, dept, level }: what an entry records about who made it
 *   FpLease.attach(opts)                  -> { who(), stamp(entry), end() }   draws the "who is working" screen and the name in the header
 *       opts.personOf(raw) -> { id, name, role, dept } ('' id = not found)   opts.onPerson(person, changed)   opts.enabled() -> false = no people
 *       list yet, so nothing is asked   opts.idleMs (default 3 minutes)   opts.header: the element the name goes into
 * NO PIN here: a badge or ID is enough to record (owner). PINs stay with supervisor approvals.
 */
(function (root) {
  'use strict';
  var IDLE_MS = 3 * 60000;
  function next(state, ev, now, idleMs) {
    var s = { person: state && state.person || null, until: state && state.until || 0 }, idle = idleMs || IDLE_MS;
    if (s.person && now >= s.until) s = { person: null, until: 0 };          // ran out: nobody holds the page
    if (ev.type === 'badge' && ev.person && ev.person.id) return { person: ev.person, until: now + idle };
    if (ev.type === 'done') return { person: null, until: 0 };
    if (ev.type === 'touch' && s.person) s.until = now + idle;               // activity renews; it never starts a lease
    return s;
  }
  function by(p) { return p && p.id ? { id: p.id, name: p.name || '', dept: p.dept || '', level: p.role || '' } : null; }

  function attach(opts) {
    var doc = root.document, st = { person: null, until: 0 }, lastId = '', idle = opts.idleMs || IDLE_MS, enabled = opts.enabled || function () { return true; };
    var css = doc.createElement('style');
    css.textContent = '#fp-lease{position:fixed;inset:0;background:var(--bg,#f2f4f7);z-index:60;display:none;align-items:center;justify-content:center}' +
      '#fp-lease.on{display:flex} #fp-lease .box{background:#fff;border:1px solid #cfd6df;border-radius:10px;padding:18px;width:340px;text-align:center}' +
      '#fp-lease h2{margin:0 0 4px;font-size:22px} #fp-lease input{font-size:26px;width:100%;box-sizing:border-box;text-align:center;min-height:52px;margin:10px 0 4px}' +
      '#fp-lease .keys{display:grid;grid-template-columns:repeat(3,1fr);gap:6px;margin-top:8px} #fp-lease .keys button{min-height:56px;font-size:22px;font-weight:600}' +
      '#fp-lease .keys button.go{background:var(--ok,#1f7a3d);border-color:var(--ok,#1f7a3d);color:#fff} #fp-lease .msg{min-height:20px;color:#a22;font-size:14px}' +
      '#fp-who{display:none;align-items:center;gap:8px;font-size:14px;margin-right:8px} #fp-who.on{display:inline-flex} #fp-who button{min-height:34px}';
    doc.head.appendChild(css);
    var el = doc.createElement('div'); el.id = 'fp-lease';
    el.innerHTML = '<div class="box"><h2>Who is working?</h2><div class="small">Scan your badge or type your ID</div><input id="fp-lease-id" inputmode="none" autocomplete="off"><div class="msg" id="fp-lease-msg"></div>' +
      '<div class="keys">' + ['1', '2', '3', '4', '5', '6', '7', '8', '9', 'Clear', '0', 'OK'].map(function (k) { return '<button type="button" data-lk="' + k + '"' + (k === 'OK' ? ' class="go"' : '') + '>' + k + '</button>'; }).join('') + '</div></div>';
    doc.body.appendChild(el);
    var who = doc.createElement('span'); who.id = 'fp-who'; who.innerHTML = '<b id="fp-who-name"></b><button type="button" id="fp-who-done" title="Finish: the next person scans their own badge">Done</button>';
    var head = opts.header || doc.querySelector('header'); if (head) head.insertBefore(who, head.querySelector('button') || null);
    var box = el.querySelector('#fp-lease-id'), msg = el.querySelector('#fp-lease-msg');
    var KEY = 'fp-lease', keep = function () { try { if (st.person) root.sessionStorage.setItem(KEY, JSON.stringify({ id: st.person.id, until: st.until })); else root.sessionStorage.removeItem(KEY); } catch (e) { } };
    try { var kept = JSON.parse(root.sessionStorage.getItem(KEY) || 'null'), kp = kept && kept.until > Date.now() ? opts.personOf(kept.id) : null; if (kp && kp.id) { st = { person: kp, until: kept.until }; lastId = kp.id; } } catch (e) { }   // the same person moving to another form in this window is not asked again
    function active() { return enabled() && st.person && Date.now() < st.until ? st.person : null; }
    function paint() {
      var on = enabled() && !active(); if (on && !el.classList.contains('on')) { box.value = ''; msg.textContent = ''; }
      el.classList.toggle('on', on); if (on && doc.activeElement !== box) box.focus();
      var p = active(); who.classList.toggle('on', !!p); if (p) doc.getElementById('fp-who-name').textContent = p.name + (p.dept ? ' · ' + p.dept : '');
    }
    function badge() {
      var raw = box.value.trim(); if (!raw) return; var p = opts.personOf(raw);
      if (!p || !p.id) { msg.textContent = 'ID ' + raw + ' was not found. Ask a supervisor to add it.'; box.value = ''; return; }
      var changed = p.id !== lastId; lastId = p.id; st = next(st, { type: 'badge', person: p }, Date.now(), idle); keep(); paint(); if (opts.onPerson) opts.onPerson(p, changed);
    }
    el.addEventListener('click', function (ev) { var b = ev.target.closest('[data-lk]'); if (!b) return; var k = b.dataset.lk; if (k === 'OK') return badge(); box.value = k === 'Clear' ? '' : box.value + k; msg.textContent = ''; box.focus(); });
    box.addEventListener('keydown', function (ev) { if (ev.key === 'Enter') { ev.preventDefault(); badge(); } });
    who.addEventListener('click', function (ev) { if (ev.target.id === 'fp-who-done') { st = next(st, { type: 'done' }, Date.now(), idle); keep(); paint(); } });
    ['pointerdown', 'keydown'].forEach(function (t) { doc.addEventListener(t, function (ev) { if (el.contains(ev.target)) return; st = next(st, { type: 'touch' }, Date.now(), idle); keep(); }, true); });
    root.setInterval(paint, 1000); paint();
    return { who: active, stamp: function (e) { var b = by(active()); if (b) e.by = b; return e; }, end: function () { st = { person: null, until: 0 }; paint(); }, paint: paint };
  }
  var api = { next: next, by: by, attach: attach, IDLE_MS: IDLE_MS };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.FpLease = api;
})(typeof window !== 'undefined' ? window : globalThis);
