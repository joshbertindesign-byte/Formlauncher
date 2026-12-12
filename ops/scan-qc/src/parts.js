/* ---------- part library: parts with a drawing outline get our own measurements and overlay ----------
   The library (part outlines, limits, dimension definitions) is plant data and is NOT in this page: it is loaded at start from the
   cloud document 'scanqc-library' (published by the host from scanqc-library.json), with this PC's last copy as the offline fallback.
   To add a part: extract its outline + limits from the inspection-sheet PDF, add it to the library source and republish. */
var PARTS = {};
var LIB = null;
function applyLibrary(lib) {
  LIB = lib; Object.keys(PARTS).forEach(function (k) { delete PARTS[k]; });
  Object.keys(lib.parts || {}).forEach(function (k) { PARTS[k] = lib.parts[k]; });   // parts with full measurements and limits
  var AUTO_OUTLINES = lib.auto || {};
  Object.keys(AUTO_OUTLINES).forEach(function (k) {
    var o = AUTO_OUTLINES[k]; PARTS[k] = { outline: o.pts, holes: o.holes || [], scale: o.scale, th0: null, features: false, drawing: o.sheet.replace(/\.json$/, '') + ' (outline fitted to scans, IoU ' + o.meanIou + ')', grid: QC.gridFor(o.pts) };
  });
  // face-pair dimensions (tools/infer-dims.js): tier 'tracks' = followed the scanner on test scans (counts toward the verdict), 'approx' = same average but scatter not proven (shown with ~)
  var AUTO_DIMS = lib.dims || {};
  Object.keys(AUTO_DIMS).forEach(function (k) {
    if (!PARTS[k]) return; var defs = AUTO_DIMS[k]; PARTS[k].dimDefs = defs.map(function (d) { return { tool: d.tool, axis: d.axis, a: d.a, b: d.b, lo: d.lo, hi: d.hi }; });
    PARTS[k].dimTier = {}; defs.forEach(function (d) { PARTS[k].dimTier[d.tool] = d.tier; }); PARTS[k].dimVer = 1;
  });
}
// where the library comes from: the cloud (this PC's sign-in, same as the other pages), else the copy this PC kept last time
async function loadLibrary() {
  var lib = null, why = '';
  try {
    if (window.FpData && window.FP_DEVICE) { var L = FpData.create({ config: window.FP_DEVICE, streams: [], racks: false, version: 'scanqc' }); lib = await L.getDoc('scanqc-library', { maxAgeMs: 600000 }); if (lib && lib.parts) { try { await kvPut('library', lib); } catch (e) { } } else lib = null; }
    else why = 'this PC is not set up (no device settings)';
  } catch (e) { why = String(e); lib = null; }
  if (!lib) { try { lib = await kvGet('library'); } catch (e) { lib = null; } }
  if (lib && lib.parts) { applyLibrary(lib); return true; }
  return why || 'the part library has not been published yet';
}
/* ---------- profile identity: the scanner, the ERP and the drawings name the same profile differently. The library carries every known name -> one permanent
   PL- ID (library/identity.json). A name the library does not know has no ID: it is shown as such, never guessed. ---------- */
function profileId(name) { var P = LIB && LIB.profiles; return (P && P.names[String(name).toUpperCase().trim()]) || null; }
function profileInfo(name) { var id = profileId(name); return id ? LIB.profiles.info[id] : null; }
function profileTag(name) { var id = profileId(name); return id || (LIB && LIB.profiles ? 'no library ID' : ''); }
// a scanner name with no outline of its own uses the outline filed under another name of the SAME profile ID
function linkPartsById(names) {
  var byId = {}; Object.keys(PARTS).forEach(function (k) { var id = profileId(k); if (id && !byId[id]) byId[id] = k; });
  names.forEach(function (n) { var id = profileId(n); if (!PARTS[n] && id && byId[id]) PARTS[n] = PARTS[byId[id]]; });
}
function itemName(p, t) {
  var L = PARTS[p]; if (!L || !L.items) return '';
  for (var i = 0; i < L.items.length; i++) if (L.items[i].tool === t) return L.items[i].name;
  if (L.walls && L.walls.tools.indexOf(t) >= 0) return 'wall thickness';
  return '';
}

function partK(p) { return PARTS[p].scale / QC.PPI; }
function partBounds(p) {
  if (!PARTS[p]) return { x0: -66, x1: 40, y0: -28, y1: 15 };
  var V = PARTS[p].outline, x0 = 1e9, x1 = -1e9, y0 = 1e9, y1 = -1e9; V.forEach(function (q) { x0 = Math.min(x0, q[0]); x1 = Math.max(x1, q[0]); y0 = Math.min(y0, q[1]); y1 = Math.max(y1, q[1]); });
  var m = Math.max(x1 - x0, y1 - y0) * .05; return { x0: x0 - m, x1: x1 + m, y0: y0 - m, y1: y1 + m };
}
