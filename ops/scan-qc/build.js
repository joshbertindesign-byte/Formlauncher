// Builds from src/:  ScanQC.html (the program, no plant data) and scanqc-library.json (the part library: outlines, limits, dimension definitions).
// The library is published to the cloud (document 'scanqc-library') by the host; the page loads it at start.  Usage: node build.js [outfile] [libraryfile]
const fs = require('fs'), path = require('path');
const S = f => fs.readFileSync(path.join(__dirname, 'src', f), 'utf8');
const outline = JSON.stringify(JSON.parse(S('outline-V819.json')).map(p => [+p[0].toFixed(4), +p[1].toFixed(4)]));
const auto = {}; for (const f of fs.readdirSync(path.join(__dirname, 'src', 'outlines'))) if (f.endsWith('.json') && !f.endsWith('.dims.json')) { const o = JSON.parse(S('outlines/' + f)); auto[o.part] = { pts: o.pts, scale: o.scale, sheet: o.sheet, meanIou: o.meanIou, holes: (o.holes || []).map(h => h.map(p => [+p[0].toFixed(4), +p[1].toFixed(4)])) }; }
// face-pair dimension definitions found by tools/infer-dims.js: keep the ones that tracked the scanner on test scans
const tierOf = d => (Math.abs(d.meanDiff) <= .012 && d.sd <= .006 && d.r >= .7) ? 'tracks' : (Math.abs(d.meanDiff) <= .01 && d.sd <= .006) ? 'approx' : 'none';
const dims = {}; for (const f of fs.readdirSync(path.join(__dirname, 'src', 'outlines'))) if (f.endsWith('.dims.json')) {
  const o = JSON.parse(S('outlines/' + f)), defs = o.dims.map(d => ({ tool: d.tool, axis: d.axis, a: +d.a.pos.toFixed(3), b: +d.b.pos.toFixed(3), lo: +d.band[0].toFixed(3), hi: +d.band[1].toFixed(3), tier: tierOf(d), diff: d.meanDiff, r: d.r })).filter(d => d.tier !== 'none');
  if (defs.length) dims[o.part] = defs;
}
const js = ['engine.js', 'data.js', 'parts.js', 'view-trends.js', 'view-report.js', 'view-avg.js', 'view-drift.js', 'main.js'].map(S).join('\n').replace(/if \(typeof module[^\n]*\n/, '');
if (/<\/script/i.test(js)) throw new Error('script end tag inside js');
if (/__OUTLINE_V819__|__AUTO__|__DIMS__/.test(js)) throw new Error('old data placeholder left in the program');
const html = S('index.tpl.html').replace('/*__CSS__*/', () => S('style.css')).replace('/*__JS__*/', () => js);
const out = process.argv[2] || path.join(__dirname, 'ScanQC.html');
fs.writeFileSync(out, html);
const spec = JSON.parse(S('v819.spec.json')); spec.outline = JSON.parse(outline);
// profile identity (library/profiles.json from tools/buildlibrary.py): every known name -> permanent PL- ID. ERP names count only when the link is auto or confirmed.
const profiles = { names: {}, info: {} }, catFile = path.join(__dirname, 'library', 'profiles.json');
if (fs.existsSync(catFile)) for (const p of JSON.parse(fs.readFileSync(catFile, 'utf8')).profiles) {
  const e = p.erp.find(x => x.erp.toUpperCase() === p.name.toUpperCase()) || p.erp.find(x => x.active) || p.erp[0];
  profiles.info[p.id] = { name: p.name, title: e ? e.label : '', status: p.status };
  for (const n of [p.name].concat(p.aliases.map(a => a.name))) { const k = n.toUpperCase().trim(); if (profiles.names[k] && profiles.names[k] !== p.id) throw new Error('name ' + n + ' belongs to two profiles: ' + profiles.names[k] + ' and ' + p.id); profiles.names[k] = p.id; }
}
const noId = ['V819'].concat(Object.keys(auto)).filter(k => !profiles.names[k.toUpperCase()]);
const lib = { version: 1, saved: new Date().toISOString(), parts: { V819: spec }, auto: auto, dims: dims, profiles: profiles };
const libOut = process.argv[3] || path.join(path.dirname(out), 'scanqc-library.json');
fs.writeFileSync(libOut, JSON.stringify(lib));
console.log('profile IDs:', Object.keys(profiles.info).length, 'profiles,', Object.keys(profiles.names).length, 'names;', noId.length ? 'PARTS WITH NO ID: ' + noId.join(', ') : 'every part with an outline has an ID');
console.log('wrote', out, html.length, 'bytes (no plant data); library', libOut, fs.statSync(libOut).size, 'bytes; dims:', Object.keys(dims).map(k => k + ' ' + dims[k].length).join(', '));
