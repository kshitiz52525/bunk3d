// Drives the whole new-student onboarding in a browser against the REAL staging backend.
//   Start the app with the .env present (pnpm --filter @bunk3d/mobile exec expo start --web --port 8081), then:
//   CHROMIUM=<path to Chrome> node apps/mobile/e2e/real-onboarding.mjs [screenshot-dir]
// It creates a throwaway student, injects its session (phone sign-in is not enabled on staging yet), and deletes it at the end.
// Keys are read from the Supabase CLI into this process only.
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
const url = `https://${ref}.supabase.co`;
const admin = createClient(url, key('service_role'), { auth: { persistSession: false } });
const out = process.argv[2];
if (out) mkdirSync(out, { recursive: true });
const stamp = Date.now().toString(36);
const email = `ui-${stamp}@bunk3d-test.example`, password = `Pw-${stamp}-aA1!`;

const { data: u, error } = await admin.auth.admin.createUser({ email, password, email_confirm: true });
if (error) throw error;
const anon = createClient(url, key('anon'), { auth: { persistSession: false } });
const { data: signed, error: e2 } = await anon.auth.signInWithPassword({ email, password });
if (e2) throw e2;

const results = [];
const check = (n, ok, x = '') => { results.push(ok); console.log(`${ok ? 'PASS' : 'FAIL'}  ${n}${x ? ' — ' + x : ''}`); };
const browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
try {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 } });
  await ctx.addInitScript(([k, v]) => localStorage.setItem(k, v), [`sb-${ref}-auth-token`, JSON.stringify(signed.session)]);
  const p = await ctx.newPage();
  const errs = [];
  p.on('pageerror', (e) => errs.push(e.message));
  p.on('console', (m) => ['error', 'warning'].includes(m.type()) && errs.push(m.text().slice(0, 200)));
  const shot = async (n) => { if (out) { await p.waitForTimeout(600); await p.screenshot({ path: `${out}/real-${n}.png` }); } };
  const path = () => new URL(p.url()).pathname;

  await p.goto(BASE + '/', { timeout: 120000 }); await p.waitForTimeout(4000);
  check('saved real session lands on the college step', path() === '/onboarding/college', path());
  check('real campuses are listed', (await p.getByText('Atria University').count()) > 0 && (await p.getByText('Christ University').count()) > 0);
  await shot('1-college');
  await p.getByRole('button', { name: /Atria University/ }).click();
  await p.waitForURL('**/onboarding/verify', { timeout: 15000 });
  await p.getByLabel('College email name').fill(`ui.${stamp}`);
  await p.getByRole('button', { name: 'Send code' }).click();
  await p.getByLabel('6-digit code input').waitFor({ timeout: 20000 });
  check('the deployed function accepted the college email', true);
  await p.getByLabel('6-digit code input').fill('000000'); await p.getByRole('button', { name: 'Verify & continue' }).click();
  await p.getByText('Wrong code').waitFor({ timeout: 15000 });
  check('a wrong code shows an error', true);
  await shot('2-wrong-code');
  await p.getByLabel('6-digit code input').fill('123456'); await p.getByRole('button', { name: 'Verify & continue' }).click();
  await p.waitForURL('**/onboarding/profile', { timeout: 20000 });
  check('the right code moves on to the profile', true);

  await p.getByLabel('Full name').fill('Test Student'); await p.getByLabel('Username').fill(`ui${stamp}`);
  await p.getByLabel(/Date of birth/).fill('14032005');
  for (const [lab, val] of [['Degree', 'B.Tech'], ['Dept', 'CSE'], ['Year', '3rd']]) { await p.getByRole('button', { name: new RegExp(lab) }).click(); await p.getByRole('button', { name: val }).click(); }
  await p.getByText('free', { exact: true }).waitFor({ timeout: 15000 });
  check('username availability is checked against the real database', true);
  await shot('3-profile');
  await p.getByRole('button', { name: 'Next' }).click();
  await p.waitForURL('**/onboarding/interests', { timeout: 20000 });
  for (const l of ['Coding', 'Startups', 'Memes']) await p.getByRole('button', { name: l }).click();
  await p.getByRole('button', { name: 'Find notes' }).click();
  await p.getByRole('button', { name: 'Next' }).click();
  await p.waitForURL('**/onboarding/clubs', { timeout: 20000 });
  await p.getByText('GDG Atria').waitFor({ timeout: 15000 });
  check('real clubs are listed with member counts', (await p.getByText('Robotics Society').count()) > 0);
  await p.getByRole('button', { name: /Join GDG/ }).click(); await p.getByRole('button', { name: /Request Robotics/ }).click();
  await p.getByRole('button', { name: /^Joined GDG/ }).waitFor({ timeout: 15000 });
  await p.getByRole('button', { name: /^Pending Robotics/ }).waitFor({ timeout: 15000 });
  check('joining an open club and requesting an approval club both work', true);
  await shot('4-clubs');
  await p.getByRole('button', { name: 'Next' }).click();
  await p.waitForURL('**/onboarding/guidelines', { timeout: 20000 });
  await p.getByRole('checkbox').click(); await p.getByRole('button', { name: 'Enter Bunk3d' }).click();
  await p.waitForURL('**/tea', { timeout: 20000 });
  check('finishing onboarding opens the app', path() === '/tea', path());
  await p.waitForTimeout(2500); await shot('5-tea');
  check('the header shows the real student initials', (await p.getByText('TS', { exact: true }).count()) > 0);

  await p.reload(); await p.waitForTimeout(5000);
  check('a reload keeps the student signed in', path() === '/tea', path());

  const { data: db } = await admin.from('users').select('onboarding, verified_status, campus_id').eq('id', u.user.id).single();
  const { data: prof } = await admin.from('profiles').select('name, username, interests, goals').eq('user_id', u.user.id).single();
  const { data: mem } = await admin.from('club_members').select('state').eq('user_id', u.user.id);
  check('database: onboarding done and verified', db.onboarding === 'done' && db.verified_status === 'verified');
  check('database: profile saved', prof.name === 'Test Student' && prof.interests.length === 3 && prof.goals.length === 1);
  check('database: club memberships saved', mem.map((m) => m.state).sort().join() === 'joined,pending');
  const relevant = [...new Set(errs)].filter((e) => !/Download the React DevTools/.test(e));
  check('no browser console errors or warnings', relevant.length === 0, relevant.slice(0, 2).join(' | '));
} finally {
  await browser.close();
  await admin.auth.admin.deleteUser(u.user.id);
}
const failed = results.filter((r) => !r).length;
console.log(`\n${results.length - failed}/${results.length} passed`);
process.exit(failed ? 1 : 0);
