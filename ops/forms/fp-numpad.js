/* fp-numpad.js - the on-screen number pad for terminals with no keyboard (ported from the old Shift sheet, same keys and behaviour).
 *   FpNumpad.key(value, k)      pure: the new text after pressing key k ('0'-'9', '.', 'back', 'clear')
 *   FpNumpad.attach(opts)       draws the pad along the bottom and shows it while a box marked data-pad is focused
 *     opts.main      the element that holds the boxes (default: the <main> element)
 * A box asks for the pad with data-pad="1" (and inputmode="none" so Windows does not raise its own keyboard).
 * Keys: 7 8 9 back clear / 4 5 6 . Next / 1 2 3 0 Done. Next moves to the next pad box; Done closes the pad.
 * A real key (a keyboard or a bar code scanner) tucks the pad away until a box is tapped again.
 * LETTERS (owner, 14 Dec 2026: a built-in letter keyboard, so its place on the screen is controlled): a box marked data-pad="abc" gets the letter
 * keyboard instead: digits, q-p, a-l, z-m, Shift (one letter; on by itself at the start of an empty box and after a full stop), space, back,
 * Clear, Next, Done. FpNumpad.keyAbc(value, k, shift) is its pure part. It is about 300 px high.
 * Every press fires an 'input' event on the box, so the page needs no pad-specific code. Pad height is about 236 px; while it is open the page
 * may scroll (the box is centred in the free area), because nothing else can be done on a screen that small. */
(function (root) {
  'use strict';
  function key(value, k) {
    var v = String(value == null ? '' : value);
    if (k === 'back') return v.slice(0, -1);
    if (k === 'clear') return '';
    if (k === '.') return v.indexOf('.') >= 0 ? v : (v ? v + '.' : '0.');
    if (/^[0-9]$/.test(k)) return v + k;
    return v;
  }
  function keyAbc(value, k, shift) {   // the new text after pressing key k on the letter keyboard
    var v = String(value == null ? '' : value);
    if (k === 'back') return v.slice(0, -1);
    if (k === 'clear') return '';
    if (k === 'space') return v && v.slice(-1) !== ' ' ? v + ' ' : v;
    if (typeof k === 'string' && k.length === 1) return v + (shift ? k.toUpperCase() : k);
    return v;
  }
  function autoShift(value) { var v = String(value == null ? '' : value); return v === '' || /[.!?]\s$/.test(v); }
  var ABC = ['1234567890'.split(''), 'qwertyuiop'.split(''), 'asdfghjkl'.split('').concat(['back']), ['shift'].concat('zxcvbnm'.split(''), [',', '.']), ['clear', '-', '/', 'space', 'next', 'done']];
  var LAYOUT = [['7', '8', '9', 'back', 'clear'], ['4', '5', '6', '.', 'next'], ['1', '2', '3', '0', 'done']];
  var LABEL = { back: '⌫', clear: 'Clear', next: 'Next', done: 'Done' };
  function attach(opts) {
    opts = opts || {}; var doc = root.document, main = opts.main || doc.querySelector('main'), target = null;
    var css = doc.createElement('style');
    css.textContent = '#fp-pad{position:fixed;left:0;right:0;bottom:0;background:var(--padBg,#dfe6ee);border-top:2px solid var(--padLine,#9fb0c3);padding:8px;display:none;z-index:50;grid-template-columns:repeat(5,1fr);gap:6px}' +
      '#fp-pad button{min-height:56px;font-size:22px;font-weight:600;padding:0} #fp-pad button.go{background:var(--ok,#1f7a3d);border-color:var(--ok,#1f7a3d);color:#fff}' +
      'body.fp-padon #fp-pad{display:grid} body.fp-padon main{overflow:auto!important;padding-bottom:250px!important}';
    doc.head.appendChild(css);
    var pad = doc.createElement('div'); pad.id = 'fp-pad';
    pad.innerHTML = LAYOUT.map(function (row) { return row.map(function (k) { return '<button type="button" data-k="' + k + '"' + (k === 'next' || k === 'done' ? ' class="go"' : '') + '>' + (LABEL[k] || k) + '</button>'; }).join(''); }).join('');
    doc.body.appendChild(pad);
    css.textContent += '#fp-abc{position:fixed;left:0;right:0;bottom:0;background:var(--padBg,#dfe6ee);border-top:2px solid var(--padLine,#9fb0c3);padding:6px 8px;display:none;z-index:1100}' +
      '#fp-abc .kr{display:flex;gap:5px;justify-content:center;margin-bottom:5px} #fp-abc button{flex:1 1 0;max-width:92px;min-height:50px;font-size:21px;font-weight:600;padding:0}' +
      '#fp-abc button[data-k=space]{flex:5 1 0;max-width:none} #fp-abc button[data-k=clear],#fp-abc button[data-k=next],#fp-abc button[data-k=done],#fp-abc button[data-k=shift],#fp-abc button[data-k=back]{flex:1.6 1 0;max-width:150px;font-size:18px}' +
      '#fp-abc button.go{background:var(--ok,#1f7a3d);border-color:var(--ok,#1f7a3d);color:#fff} #fp-abc button.on{background:#1f3d63;color:#fff}' +
      'body.fp-abcon #fp-abc{display:block} body.fp-abcon main{overflow:auto!important;padding-bottom:320px!important}';
    var abc = doc.createElement('div'), shift = false; abc.id = 'fp-abc';
    var ABCLABEL = { back: '\u232b', clear: 'Clear', next: 'Next', done: 'Done', shift: 'Shift', space: 'Space' };
    function drawAbc() { abc.innerHTML = ABC.map(function (row) { return '<div class="kr">' + row.map(function (k) { return '<button type="button" data-k="' + (k === '"' ? '&quot;' : k) + '" class="' + (k === 'next' || k === 'done' ? 'go' : (k === 'shift' && shift ? 'on' : '')) + '">' + (ABCLABEL[k] || (shift ? k.toUpperCase() : k)) + '</button>'; }).join('') + '</div>'; }).join(''); }
    drawAbc(); doc.body.appendChild(abc);
    function isAbc(t) { return !!(t && t.dataset && t.dataset.pad === 'abc'); }
    function show(on) { var a = !!on && isAbc(target); doc.body.classList.toggle('fp-padon', !!on && !a); doc.body.classList.toggle('fp-abcon', a); if (a) { shift = autoShift(target.value); drawAbc(); } if (!on) target = null; }
    function padOpen() { return doc.body.classList.contains('fp-padon') || doc.body.classList.contains('fp-abcon'); }
    abc.addEventListener('pointerdown', function (e) { e.preventDefault(); });
    abc.addEventListener('click', function (e) {
      var b = e.target.closest('button'); if (!b || !target) return;
      if (!doc.contains(target)) { show(false); return; }
      var k = b.dataset.k, t = target;
      if (k === 'shift') { shift = !shift; drawAbc(); return; }
      if (k === 'done') { t.dispatchEvent(new Event('change', { bubbles: true })); if (doc.activeElement && doc.activeElement.blur) doc.activeElement.blur(); show(false); return; }
      if (k === 'next') { var all = boxes(), i = all.indexOf(t), n = all[i + 1]; t.dispatchEvent(new Event('change', { bubbles: true })); if (n && doc.contains(n)) n.focus(); else { if (doc.activeElement && doc.activeElement.blur) doc.activeElement.blur(); show(false); } return; }
      t.value = keyAbc(t.value, k, shift); var s2 = autoShift(t.value); if (s2 !== shift) { shift = s2; drawAbc(); }
      t.dispatchEvent(new Event('input', { bubbles: true }));
    });
    function boxes() { return Array.prototype.slice.call(doc.querySelectorAll('[data-pad]')); }
    doc.addEventListener('focusin', function (e) {
      var t = e.target;
      if (t.dataset && t.dataset.pad) { target = t; show(true); try { t.scrollIntoView({ block: 'center' }); } catch (_) { } }
      else if (!(t.closest && (t.closest('#fp-pad') || t.closest('#fp-abc')))) show(false);
    });
    doc.addEventListener('click', function (e) { var t = e.target; if (t.dataset && t.dataset.pad && !padOpen()) { target = t; show(true); try { t.scrollIntoView({ block: 'center' }); } catch (_) { } } });   // tapping the box that already has focus brings the pad back after a real key tucked it away
    pad.addEventListener('pointerdown', function (e) { e.preventDefault(); });   // keep the focus in the box
    pad.addEventListener('click', function (e) {
      var b = e.target.closest('button'); if (!b || !target) return;
      if (!doc.contains(target)) { show(false); return; }   // the page redrew and the box is gone
      var k = b.dataset.k, t = target;
      if (k === 'done') { t.dispatchEvent(new Event('change', { bubbles: true })); if (doc.activeElement && doc.activeElement.blur) doc.activeElement.blur(); show(false); return; }
      if (k === 'next') { var all = boxes(), i = all.indexOf(t), n = all[i + 1]; t.dispatchEvent(new Event('change', { bubbles: true })); if (n) n.focus(); else { if (doc.activeElement && doc.activeElement.blur) doc.activeElement.blur(); show(false); } return; }
      t.value = key(t.value, k); t.dispatchEvent(new Event('input', { bubbles: true }));
    });
    doc.addEventListener('keydown', function (e) { if (!e.ctrlKey && !e.altKey && !e.metaKey && e.key && e.key.length === 1 && padOpen() && !(e.target.closest && (e.target.closest('#fp-pad') || e.target.closest('#fp-abc')))) show(false); }, true);   // a real key: tuck the pad away
    if (root.MutationObserver && main) new root.MutationObserver(function () { if (target && !doc.contains(target)) show(false); }).observe(main, { childList: true, subtree: true });
    return { show: show, element: pad, letters: abc };
  }
  var api = { key: key, keyAbc: keyAbc, autoShift: autoShift, attach: attach, LAYOUT: LAYOUT, ABC: ABC };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.FpNumpad = api;
})(typeof window !== 'undefined' ? window : globalThis);
