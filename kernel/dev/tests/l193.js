// 0.72.2 Sign-in PIN pad: while a PIN is being checked (a few seconds on a share) the pad takes nothing more: digits pressed or typed
// meanwhile are ignored, the keys look off, "Checking your PIN…" shows; when the check ends (wrong PIN) the pad is clear and takes a new PIN.
const start = require('./dummies/base.js');
(async () => {
  const bad = [];
  const expect = (what, ok, got) => { if (!ok) bad.push(`${what}: ${typeof got === 'string' ? got : JSON.stringify(got)}`); };
  const A = await start({ seed: 'dummies/snap15b.json', at: '2026-11-24T09:00:00-06:00' });
  const { p, w, errs } = A;
  p.on('dialog', d => d.accept().catch(() => {}));
  await w(2500);
  await p.evaluate(async () => { await FP.users.create({ name: 'Pat Operator', roles: ['user'], tempPin: '918273' }); await FP.users.signOut().catch(() => {}); });
  // a slow check: every verify takes 2.5 s and is counted
  await p.evaluate(() => { window.__verifies = []; const v = FP.users.verify; FP.users.verify = async (id, pin) => { window.__verifies.push(pin); await new Promise(r => setTimeout(r, 2500)); return v(id, pin); }; });
  await p.evaluate(() => { FP.users.gate({ mode: 'signin' }); });
  await w(1200);
  await p.locator('.fp-u-list button:has-text("Pat Operator")').click(); await w(500);
  const dots = () => p.$$eval('.fp-u-dots span.on', l => l.length);
  const key = d => p.locator(`.fp-u-keys button[aria-label="${d}"]`).click();
  for (const d of '111111') await key(d);
  await w(600);
  expect('the pad is clear and marked busy', (await dots()) === 0 && await p.$eval('.fp-u-keys', x => x.classList.contains('busy')), await dots());
  for (const d of '2222') await p.keyboard.press(d);   // typed meanwhile (the keys themselves cannot be clicked)
  await w(100);
  expect('digits typed meanwhile are ignored', (await dots()) === 0, await dots());
  expect('it says it is checking', /Checking your PIN/.test(await p.$eval('.fp-u-msg', x => x.innerText)), await p.$eval('.fp-u-msg', x => x.innerText));
  await w(2600);
  expect('only the first PIN was checked', (await p.evaluate(() => window.__verifies)).join() === '111111', await p.evaluate(() => window.__verifies));
  expect('the pad is free again, empty, with the wrong-PIN message', !(await p.$eval('.fp-u-keys', x => x.classList.contains('busy'))) && (await dots()) === 0 && /\S/.test(await p.$eval('.fp-u-msg', x => x.innerText)) && !/Checking/.test(await p.$eval('.fp-u-msg', x => x.innerText)), await p.$eval('.fp-u-msg', x => x.innerText));
  for (const d of '918273') await key(d);
  await w(3500);
  expect('a new PIN is taken and signs in (a temporary PIN asks for a new one)', (await p.evaluate(() => window.__verifies)).length === 2 && /Choose your own PIN/.test(await p.$eval('.fp-u', x => x.innerText)), await p.evaluate(() => window.__verifies));
  await A.b.close();
  errs.forEach(x => bad.push('page: ' + x));
  console.log('errs      :', JSON.stringify(bad));
  if (bad.length) process.exit(1);
})().catch(e => { console.error('FAIL', e && e.stack || e); process.exit(1); });
