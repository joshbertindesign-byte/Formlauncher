/* fp-form-live.js - the live parts of a form screen that both form pages share: "show only when" / "required when" rules, calculated fields,
 * and the several-choices control. The rules themselves live in fp-staged.js (holds, calcsOf); this file only draws and updates them.
 *   LV.scopeOf(stage, values, ctx, def) the values plus the calculated fields (all screens' when def is given), for S.holds
 *   LV.hidden(f, scope) / LV.needed(f, scope)
 *   LV.ctl(f, id, v, scope, esc)        html for a calculated field (read-only) or a several-choices field
 *   LV.apply(stage, values, ctx, root)  updates hidden fields, calculated numbers and required stars in place (no redraw, typing keeps focus)
 *   LV.toggle(values, name, option)     ticks / unticks one choice of a several-choices field
 * Fields carry data-fld="<name>" on their label and control cells; a calculated value has data-calc, a star has data-star. */
(function (root) {
  'use strict';
  var S = root.FpStaged || (typeof require !== 'undefined' ? require('./fp-staged.js') : null);
  function scopeOf(st, values, ctx, def) { return { values: def ? S.valuesWithCalcs(def, values) : Object.assign({}, values || {}, S.calcsOf(st || {}, values)), ctx: ctx || {} }; }
  var hidden = function (f, sc) { return !!(f.when && !S.holds(f.when, sc)); };
  var needed = function (f, sc) { return !!(f.required || (f.requiredWhen && S.holds(f.requiredWhen, sc))); };
  function ctl(f, id, v, sc, esc) {
    if (f.type === 'calc') { var c = sc.values[f.name]; return '<b data-calc="' + esc(f.name) + '" style="font-size:18px">' + (c == null ? '&ndash;' : esc(c)) + '</b>' + (f.min != null || f.max != null ? ' <span class="small">(allowed ' + esc(f.min == null ? '' : f.min) + ' &ndash; ' + esc(f.max == null ? '' : f.max) + ')</span>' : ''); }
    if (f.type === 'multi') { var on = Array.isArray(v) ? v : []; return '<span class="seg">' + (f.options || []).map(function (o) { return '<button type="button" data-tog="' + esc(id) + '" data-v="' + esc(o) + '" class="' + (on.indexOf(o) >= 0 ? 'on' : '') + '">' + esc(o) + '</button>'; }).join('') + '</span>'; }
    return '';
  }
  function apply(st, values, ctx, rootEl, def) {
    var sc = scopeOf(st, values, ctx, def), d = rootEl || document;
    (st.fields || []).forEach(function (f) {
      var q = function (a, n) { return d.querySelectorAll('[' + a + '="' + String(n).replace(/"/g, '\\"') + '"]'); };
      Array.prototype.forEach.call(q('data-fld', f.name), function (e) { e.style.display = hidden(f, sc) ? 'none' : ''; });
      Array.prototype.forEach.call(q('data-star', f.name), function (e) { e.textContent = needed(f, sc) ? ' *' : ''; });
      if (f.type === 'calc') Array.prototype.forEach.call(q('data-calc', f.name), function (e) { var c = sc.values[f.name]; e.textContent = c == null ? '–' : c; });
    });
  }
  function toggle(values, name, opt) { var a = Array.isArray(values[name]) ? values[name].slice() : [], i = a.indexOf(opt); if (i >= 0) a.splice(i, 1); else a.push(opt); values[name] = a; return a; }
  var api = { scopeOf: scopeOf, hidden: hidden, needed: needed, ctl: ctl, apply: apply, toggle: toggle };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.FpFormLive = api;
})(typeof window !== 'undefined' ? window : globalThis);
