// What merely loading the pages and signing in runs (every module's top-level code, start-up, and the PIN sign-in that base.js does for
// every test), so a test counts as touching a file only for functions beyond this. Opens the editor (signing in as the tests do), then
// the launcher, on a seed, with no other interaction, and idles 2 s on each.
// Rebuild after a kernel change:  cd kernel/dev/tests && TZ=America/Chicago node cov-baseline.js   (needs the seed dummies/snap14.json; see docs/TESTING.md)
// Writes out/cov/cov-baseline.json; this script copies it to cov-baseline.json (committed).
process.env.FP_COVERAGE = '1';
const fs = require('fs');
const start = require('./dummies/base.js');
(async () => {
  const { b, p, w } = await start({ seed: 'dummies/snap14.json' });
  await w(2000);
  await p.goto('file:///home/claude/kernel/launcher.html');
  await w(2000);
  await b.close();
  fs.copyFileSync(__dirname + '/out/cov/cov-baseline.json', __dirname + '/cov-baseline.json');
  console.log('cov-baseline.json written');
})().catch(e => { console.error('FAIL', e && e.stack || e); process.exit(1); });
