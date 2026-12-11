// node ops/forms/make-form-js.js [--check]   writes <id>.form.js next to each <id>.form.json so a page can load a definition with a plain <script>
// (no fetch: pages run from the install folder). The cloud document form:<id>, when reachable, replaces it at run time.
const fs = require('fs'), path = require('path');
let bad = 0;
fs.readdirSync(__dirname).filter(f => f.endsWith('.form.json')).forEach(f => {
  const def = JSON.parse(fs.readFileSync(path.join(__dirname, f), 'utf8')), out = '/* GENERATED from ' + f + ' by make-form-js.js: edit the .json, then run the generator. */\n(window.FP_FORMS = window.FP_FORMS || {})[' + JSON.stringify(def.id) + '] = ' + JSON.stringify(def) + ';\n', target = path.join(__dirname, f.replace(/\.json$/, '.js'));
  if (process.argv.includes('--check')) { if (!fs.existsSync(target) || fs.readFileSync(target, 'utf8') !== out) { console.error(path.basename(target) + ' is out of step with ' + f); bad = 1; } else console.log(path.basename(target) + ' matches'); }
  else { fs.writeFileSync(target, out); console.log('wrote ' + path.basename(target)); }
});
process.exit(bad);
