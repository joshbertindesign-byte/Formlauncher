// 0.60 at the launcher: the line terminals' group is for two lines, so the launcher asks which (HERE).
const pilot = require('./dummies/pt.js');
(async () => {
  const t = await pilot({ seed: 'pilot2/snapQC.json', at: '2026-11-19T09:40:00-06:00' });
  const { p, w, say } = t;
  await t.signIn('Josh', '482913');
  const set = await p.evaluate(async () => {
    const g = (await FP.groups.list()).find(x => x.name === 'Line terminals');
    await FP.groups.update(g.id, { for: { list: 'lines', items: ['Line 1', 'Line 2'] } });
    return `for ${JSON.stringify((await FP.groups.forTerminal('T01')).for)}`;
  });
  say('set', set);
  await p.evaluate(() => FP.launcher.home()); await w(2500);
  say('asks', await t.text('#here'));
  say('HERE before', String(await p.evaluate(() => FP.fn.evaluate('HERE()', {}))));
  await p.click('#here button:text-is("Line 2")'); await w(800);
  say('HERE', `${await p.evaluate(() => FP.fn.evaluate('HERE()', {}))} · all ${JSON.stringify(await p.evaluate(() => FP.fn.evaluate('HERE("all")', {})))} · picked ${await p.$eval('#here button.on', x => x.textContent).catch(() => 'none')}`);
  await p.screenshot({ path: './out/l91-here.png' });
  // Kept on this terminal: home again, still Line 2.
  await p.evaluate(() => FP.launcher.home()); await w(2000);
  say('kept', await p.$eval('#here button.on', x => x.textContent).catch(() => 'none'));
  say('errs', JSON.stringify(t.errs));
  await t.b.close();
})();
