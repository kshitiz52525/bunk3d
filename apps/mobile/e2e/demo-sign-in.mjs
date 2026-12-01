// Signs in through the real A2 screen with the dummy code (mobile number, then email) against staging, finishes
// onboarding, signs out and signs back in. Needs demo sign-in on (see CLAUDE.md) and the app running.
//   CHROMIUM=<path to Chrome> node apps/mobile/e2e/demo-sign-in.mjs [screenshot-dir]
// Deletes the accounts it created. Keys are read from the Supabase CLI into this process only.
import { chromium } from 'playwright-core';
import { createClient } from '@supabase/supabase-js';
import { execFileSync } from 'node:child_process';
import { readFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const BASE = process.env.BASE_URL ?? 'http://localhost:8081';
const DB = join(dirname(fileURLToPath(import.meta.url)), '../../../packages/db');
const ref = readFileSync(join(DB, 'supabase/.temp/project-ref'), 'utf8').trim();
const raw = execFileSync('supabase', ['projects', 'api-keys', '--project-ref', ref, '-o', 'json'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] });
const keys = JSON.parse(raw.slice(raw.indexOf('['), raw.lastIndexOf(']') + 1));
const key = (n) => keys.find((k) => k.name === n || k.id === n).api_key;
const admin = createClient(`https://${ref}.supabase.co`, key('service_role'), { auth: { persistSession: false } });
const out = process.argv[2];
if (out) mkdirSync(out, { recursive: true });
const stamp = Date.now().toString(36);
const phone = `9${String(Date.now()).slice(-9)}`;
const mail = `showcase.${stamp}@example.com`;

const results = [];
const check = (n, ok, x = '') => { results.push(ok); console.log(`${ok ? 'PASS' : 'FAIL'}  ${n}${x ? ' - ' + x : ''}`); };
const created = new Set();
const uploads = [];
const browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
const errs = [];
let page;

async function open() {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 } });
  const p = await ctx.newPage();
  page = p;
  p.on('pageerror', (e) => errs.push(e.message));
  p.on('console', (m) => ['error', 'warning'].includes(m.type()) && errs.push(m.text().slice(0, 200)));
  await p.goto(BASE + '/', { timeout: 150000 });
  await p.getByRole('button', { name: 'Get started' }).waitFor({ timeout: 90000 });
  return { ctx, p };
}
const path = (p) => new URL(p.url()).pathname;
const shot = async (p, n) => { if (out) { await p.waitForTimeout(800); await p.screenshot({ path: `${out}/${n}.png` }); } };
const userId = async (p) => {
  const id = await p.evaluate((k) => JSON.parse(localStorage.getItem(k) ?? 'null')?.user?.id, `sb-${ref}-auth-token`);
  if (id) created.add(id);
  return id;
};
async function enterCode(p, code) {
  await p.getByLabel('6-digit code input').fill(code);
  await p.getByRole('button', { name: 'Verify', exact: true }).click();
}

try {
  // Mobile number, new student, all the way into the app.
  let { ctx, p } = await open();
  await p.getByRole('button', { name: 'Get started' }).click();
  await shot(p, '1-sign-in-phone');
  await p.getByRole('button', { name: 'Continue with Google' }).click();
  await p.getByText('Google sign-in isn’t set up yet').waitFor({ timeout: 10000 });
  check('Google says it is not set up instead of leaving the app', path(p) === '/sign-in');
  await p.getByLabel('Mobile number').fill(phone);
  await p.getByRole('button', { name: 'Send code' }).click();
  await p.getByLabel('6-digit code input').waitFor({ timeout: 20000 });
  await enterCode(p, '000000');
  await p.getByText('Wrong code').waitFor({ timeout: 20000 });
  check('phone: a wrong code is refused', (await p.getByText('3 tries left').count()) > 0);
  await enterCode(p, '123456');
  await p.waitForURL('**/onboarding/college', { timeout: 30000 });
  const phoneUser = await userId(p);
  check('phone: the dummy code signs in a new student', !!phoneUser);

  await p.getByRole('button', { name: /Atria University/ }).click();
  await p.waitForURL('**/onboarding/verify', { timeout: 15000 });
  await p.getByLabel('College email name').fill(`demo.${stamp}`);
  await p.getByRole('button', { name: 'Send code' }).click();
  await p.getByLabel('6-digit code input').waitFor({ timeout: 20000 });
  await p.getByLabel('6-digit code input').fill('123456');
  await p.getByRole('button', { name: 'Verify & continue' }).click();
  await p.waitForURL('**/onboarding/profile', { timeout: 20000 });
  check('college email code verifies the campus', true);
  await p.getByLabel('Full name').fill('Demo Student');
  await p.getByLabel('Username').fill(`demo${stamp}`);
  await p.getByLabel(/Date of birth/).fill('14032005');
  for (const [lab, val] of [['Degree', 'B.Tech'], ['Dept', 'CSE'], ['Year', '3rd']]) { await p.getByRole('button', { name: new RegExp(lab) }).click(); await p.getByRole('button', { name: val }).click(); }
  await p.getByText('free', { exact: true }).waitFor({ timeout: 15000 });
  await p.getByRole('button', { name: 'Next' }).click();
  await p.waitForURL('**/onboarding/interests', { timeout: 20000 });
  for (const l of ['Coding', 'Startups', 'Memes']) await p.getByRole('button', { name: l }).click();
  await p.getByRole('button', { name: 'Find notes' }).click();
  await p.getByRole('button', { name: 'Next' }).click();
  await p.waitForURL('**/onboarding/clubs', { timeout: 20000 });
  await p.getByText('GDG Atria').waitFor({ timeout: 15000 });
  await p.getByRole('button', { name: /Join GDG/ }).click();
  await p.getByRole('button', { name: /^Joined GDG/ }).waitFor({ timeout: 15000 });
  await p.getByRole('button', { name: 'Next' }).click();
  await p.waitForURL('**/onboarding/guidelines', { timeout: 20000 });
  await p.getByRole('checkbox').click();
  await p.getByRole('button', { name: 'Enter Bunk3d' }).click();
  await p.waitForURL('**/tea', { timeout: 20000 });
  check('onboarding ends in the feed', path(p) === '/tea');
  await shot(p, '2-tea');

  // Sign out through Settings.
  await p.goto(BASE + '/settings');
  await p.getByRole('button', { name: /Log out|Sign out/i }).first().click({ timeout: 20000 });
  await p.waitForTimeout(800);
  const confirm = p.getByRole('button', { name: /^(Log out|Sign out)$/i });
  if (path(p) === '/settings' && (await confirm.count())) await confirm.last().click();
  await p.waitForURL('**/welcome', { timeout: 20000 });
  check('sign out returns to Welcome', true);

  // Same number again: same account, straight in.
  await p.getByRole('button', { name: 'I already have an account' }).click();
  await p.getByLabel('Mobile number').fill(phone);
  await p.getByRole('button', { name: 'Send code' }).click();
  await p.getByLabel('6-digit code input').waitFor({ timeout: 20000 });
  await enterCode(p, '123456');
  await p.waitForURL('**/tea', { timeout: 30000 });
  check('returning phone user lands in the feed on the same account', (await userId(p)) === phoneUser);
  await p.reload();
  await p.waitForTimeout(5000);
  check('a reload keeps the student signed in', path(p) === '/tea', path(p));
  await ctx.close();

  // Email.
  ({ ctx, p } = await open());
  await p.getByRole('button', { name: 'Get started' }).click();
  await p.getByRole('button', { name: 'Use email instead' }).click();
  await shot(p, '3-sign-in-email');
  await p.getByLabel('Email address').fill('not-an-email');
  check('email: an invalid address cannot be submitted', await p.getByRole('button', { name: 'Send code' }).isDisabled());
  await p.getByLabel('Email address').fill(mail);
  await p.getByRole('button', { name: 'Send code' }).click();
  await p.getByLabel('6-digit code input').waitFor({ timeout: 20000 });
  await shot(p, '4-email-code');
  await enterCode(p, '000000');
  await p.getByText('Wrong code').waitFor({ timeout: 20000 });
  check('email: a wrong code is refused', true);
  await enterCode(p, '123456');
  await p.waitForURL('**/onboarding/college', { timeout: 30000 });
  const emailUser = await userId(p);
  check('email: the dummy code signs in a separate account', !!emailUser && emailUser !== phoneUser);

  // The student ID path: verification stays pending, and posting stays locked.
  await p.getByRole('button', { name: /Christ University/ }).click();
  await p.waitForURL('**/onboarding/verify', { timeout: 15000 });
  await p.getByRole('tab', { name: 'Student ID' }).click();
  const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==', 'base64');
  const [chooser] = await Promise.all([p.waitForEvent('filechooser'), p.getByRole('button', { name: 'Snap your student ID' }).click()]);
  await chooser.setFiles({ name: 'id.png', mimeType: 'image/png', buffer: png });
  await p.getByText('ID photo added').waitFor({ timeout: 15000 });
  await p.getByRole('button', { name: 'Submit ID' }).click();
  await p.waitForURL('**/onboarding/pending', { timeout: 30000 });
  check('ID photo uploads and verification is pending', true);
  await shot(p, '5-pending');
  const { data: v } = await admin.from('verifications').select('id_image_path').eq('user_id', emailUser);
  for (const row of v ?? []) if (row.id_image_path) uploads.push(row.id_image_path);

  await p.getByRole('button', { name: 'Finish my profile' }).click();
  await p.waitForURL('**/onboarding/profile', { timeout: 15000 });
  const q = p.locator('body');
  await p.getByLabel('Full name').filter({ visible: true }).fill('Pending Student');
  await p.getByLabel('Username').filter({ visible: true }).fill(`pend${stamp}`);
  await p.getByLabel(/Date of birth/).filter({ visible: true }).fill('14032005');
  for (const [lab, val] of [['Degree', 'B.Tech'], ['Dept', 'CSE'], ['Year', '3rd']]) { await p.getByRole('button', { name: new RegExp(lab) }).click(); await p.getByRole('button', { name: val }).click(); }
  await p.getByText('free', { exact: true }).waitFor({ timeout: 15000 });
  await p.getByRole('button', { name: 'Next' }).filter({ visible: true }).click();
  await p.waitForURL('**/onboarding/interests', { timeout: 20000 });
  for (const l of ['Coding', 'Startups', 'Memes']) await p.getByRole('button', { name: l }).click();
  await p.getByRole('button', { name: 'Find notes' }).click();
  await p.getByRole('button', { name: 'Next' }).filter({ visible: true }).click();
  await p.waitForURL('**/onboarding/clubs', { timeout: 20000 });
  await p.getByRole('button', { name: 'Next' }).filter({ visible: true }).click();
  await p.waitForURL('**/onboarding/guidelines', { timeout: 20000 });
  await p.getByRole('checkbox').click();
  await p.getByRole('button', { name: 'Enter Bunk3d' }).click();
  await p.waitForURL('**/tea', { timeout: 20000 });
  await p.getByText('Post after verify').filter({ visible: true }).first().waitFor({ timeout: 15000 });
  check('pending student enters the app with posting locked', (await q.innerText()).includes('Post after verify'));
  await shot(p, '6-pending-feed');

  const relevant = [...new Set(errs)].filter((e) => !/Download the React DevTools/.test(e));
  check('no browser console errors or warnings', relevant.length === 0, relevant.slice(0, 4).join(' | '));
} catch (e) {
  const seen = page ? `at ${path(page)}: ${(await page.locator('body').innerText().catch(() => '')).replace(/\s+/g, ' ').slice(-200)} | ${[...new Set(errs)].slice(0, 3).join(' | ')}` : '';
  check('run completed', false, `${String(e.message).split('\n').slice(0, 2).join(' ')} ${seen}`);
} finally {
  await browser.close();
  if (uploads.length) await admin.storage.from('id-photos').remove(uploads);
  for (const id of created) await admin.auth.admin.deleteUser(id);
}
const failed = results.filter((r) => !r).length;
console.log(`\n${results.length - failed}/${results.length} passed`);
process.exit(failed ? 1 : 0);
