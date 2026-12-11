/* fp-numpad.js - the on-screen number pad for terminals with no keyboard (ported from the old Shift sheet, same keys and behaviour).
 *   FpNumpad.key(value, k)      pure: the new text after pressing key k ('0'-'9', '.', 'back', 'clear')
 *   FpNumpad.attach(opts)       draws the pad along the bottom and shows it while a box marked data-pad is focused
 *     opts.main      the element that holds the boxes (default: the <main> element)
 * A box asks for the pad with data-pad="1" (and inputmode="none" so Windows does not raise its own keyboard).
 * Keys: 7 8 9 back clear / 4 5 6 . Next / 1 2 3 0 Done. Next moves to the next pad box; Done closes the pad.
 * A real key (a keyboard or a bar code scanner) tucks the pad away until a box is tapped again.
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
    function show(on) { doc.body.classList.toggle('fp-padon', !!on); if (!on) target = null; }
    function boxes() { return Array.prototype.slice.call(doc.querySelectorAll('[data-pad]')); }
    doc.addEventListener('focusin', function (e) {
      var t = e.target;
      if (t.dataset && t.dataset.pad) { target = t; show(true); try { t.scrollIntoView({ block: 'center' }); } catch (_) { } }
      else if (!(t.closest && t.closest('#fp-pad'))) show(false);
    });
    doc.addEventListener('click', function (e) { var t = e.target; if (t.dataset && t.dataset.pad && !doc.body.classList.contains('fp-padon')) { target = t; show(true); try { t.scrollIntoView({ block: 'center' }); } catch (_) { } } });   // tapping the box that already has focus brings the pad back after a real key tucked it away
    pad.addEventListener('pointerdown', function (e) { e.preventDefault(); });   // keep the focus in the box
    pad.addEventListener('click', function (e) {
      var b = e.target.closest('button'); if (!b || !target) return;
      if (!doc.contains(target)) { show(false); return; }   // the page redrew and the box is gone
      var k = b.dataset.k, t = target;
      if (k === 'done') { t.dispatchEvent(new Event('change', { bubbles: true })); if (doc.activeElement && doc.activeElement.blur) doc.activeElement.blur(); show(false); return; }
      if (k === 'next') { var all = boxes(), i = all.indexOf(t), n = all[i + 1]; t.dispatchEvent(new Event('change', { bubbles: true })); if (n) n.focus(); else { if (doc.activeElement && doc.activeElement.blur) doc.activeElement.blur(); show(false); } return; }
      t.value = key(t.value, k); t.dispatchEvent(new Event('input', { bubbles: true }));
    });
    doc.addEventListener('keydown', function (e) { if (!e.ctrlKey && !e.altKey && !e.metaKey && e.key && e.key.length === 1 && doc.body.classList.contains('fp-padon') && !(e.target.closest && e.target.closest('#fp-pad'))) show(false); }, true);   // a real key: tuck the pad away
    if (root.MutationObserver && main) new root.MutationObserver(function () { if (target && !doc.contains(target)) show(false); }).observe(main, { childList: true, subtree: true });
    return { show: show, element: pad };
  }
  var api = { key: key, attach: attach, LAYOUT: LAYOUT };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.FpNumpad = api;
})(typeof window !== 'undefined' ? window : globalThis);
