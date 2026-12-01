// Signs in as every mock staff account, opens every page of its console, presses the buttons on each page, and checks
// that other consoles stay closed. Fails on error states, console errors and missing pages.
//   BASE_URL=http://localhost:3000 CHROMIUM=/path/to/chrome node e2e/consoles.mjs [screenshot-dir]
import { chromium } from 'playwright-core';
import { mkdirSync } from 'node:fs';

const BASE = process.env.BASE_URL ?? 'http://localhost:3000';
const out = process.argv[2];
if (out) mkdirSync(out, { recursive: true });
const ACCOUNTS = [
  ['club.lead', '/crew-hq'], ['club.coordinator', '/crew-hq'], ['college.admin', '/college-hq'], ['brand.owner', '/collab-hq'], ['brand.member', '/collab-hq'],
  ['vendor', '/vendor'], ['finance', '/finance'], ['finance.approver', '/finance'], ['ops', '/ops'], ['ops.lead', '/ops'],
];
const CONSOLES = ['/crew-hq', '/college-hq', '/collab-hq', '/vendor', '/finance', '/ops'];
const results = [];
const check = (n, pass, x = '') => { results.push(pass); if (!pass) console.log(`FAIL  ${n}${x ? ' - ' + x : ''}`); };
const browser = await chromium.launch({ executablePath: process.env.CHROMIUM });

try {
  for (const [who, home] of ACCOUNTS) {
    const ctx = await browser.newContext({ viewport: { width: 1280, height: 860 } });
    const p = await ctx.newPage();
    let errs = [];
    p.on('pageerror', (e) => errs.push('pageerror ' + e.message.slice(0, 160)));
    p.on('console', (m) => ['error', 'warning'].includes(m.type()) && !/React DevTools|40[13]|HMR|Fast Refresh|preload/.test(m.text()) && errs.push(m.text().slice(0, 200)));
    p.on('response', (r) => r.status() >= 400 && !r.url().includes('/api/auth/') && errs.push(`http ${r.status()} ${new URL(r.url()).pathname}`));
    p.on('dialog', (d) => d.accept().catch(() => {}));
    p.setDefaultTimeout(15000);

    await p.goto(BASE + '/login', { timeout: 120000 });
    await p.getByLabel('Work email').fill(`${who}@seed.example`);
    await p.getByLabel('Password').fill('bunk3d-staff-dev');
    await p.getByRole('button', { name: 'Continue' }).click();
    await p.getByLabel('6-digit code').fill('123456');
    await p.getByRole('button', { name: 'Sign in' }).click();
    await p.waitForURL(`**${home}**`, { timeout: 90000 });
    await p.locator('.account strong').waitFor({ timeout: 90000 });
    errs = [];

    const pages = await p.locator('.side nav a, nav a').evaluateAll((as) => [...new Set(as.map((a) => a.getAttribute('href')))]);
    if (home === '/crew-hq') pages.push('/crew-hq/events/new', '/crew-hq/scanner');
    check(`${who}: console has navigation`, pages.length > 0);
    let clicked = 0;
    for (const path of pages) {
      errs = [];
      await p.goto(BASE + path, { timeout: 120000 });
      await p.waitForLoadState('networkidle').catch(() => {});
      await p.waitForTimeout(900);
      const text = (await p.locator('body').innerText()).replace(/\s+/g, ' ');
      const heading = await p.locator('h1').count();
      check(`${who} ${path}`, heading > 0 && !/That didn.t load|This page could not be found|Unhandled Runtime Error/.test(text) && errs.length === 0,
        [heading ? '' : 'no heading', /That didn.t load/.test(text) ? 'error state' : '', ...new Set(errs)].filter(Boolean).slice(0, 3).join(' | ') || text.slice(0, 120));
      if (out && who !== 'club.coordinator') await p.screenshot({ path: `${out}/web${path.replace(/\//g, '-')}.png` });

      // Press each enabled button in the page body once (not the sidebar's sign out).
      errs = [];
      const labels = await p.locator('main button:visible, .content button:visible').evaluateAll((bs) => [...new Set(bs.filter((b) => !b.disabled).map((b) => b.innerText.trim()).filter(Boolean))]);
      for (const label of labels.slice(0, 12)) {
        if (/sign out/i.test(label)) continue;
        const b = p.locator('main button:visible, .content button:visible').filter({ hasText: label }).first();
        if (!(await b.count()) || !(await b.isEnabled().catch(() => false))) continue;
        await b.click({ timeout: 4000 }).then(() => clicked++).catch(() => {});
        await p.waitForTimeout(350);
        if (!p.url().includes(path)) { await p.goto(BASE + path); await p.waitForTimeout(900); }
      }
      const after = (await p.locator('body').innerText()).replace(/\s+/g, ' ');
      check(`${who} ${path} buttons`, errs.length === 0 && !/Unhandled Runtime Error|Application error/.test(after), [...new Set(errs)].slice(0, 3).join(' | '));
    }

    for (const other of CONSOLES.filter((c) => c !== home)) {
      await p.goto(BASE + other);
      check(`${who} cannot open ${other}`, new URL(p.url()).pathname.startsWith(home), new URL(p.url()).pathname);
    }
    console.log(`done  ${who.padEnd(18)} ${pages.length} pages, ${clicked} button presses`);
    await ctx.close();
  }
} catch (e) {
  check('run completed', false, String(e.message).split('\n').slice(0, 3).join(' '));
} finally {
  await browser.close();
}
const failed = results.filter((r) => !r).length;
console.log(`\n${results.length - failed}/${results.length} passed`);
process.exit(failed ? 1 : 0);
