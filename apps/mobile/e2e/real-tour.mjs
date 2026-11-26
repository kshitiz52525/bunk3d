// Clicks through every student-app screen against the REAL staging backend as a throwaway student, collecting console
// errors and failed backend calls. Start the app with .env present first.
//   CHROMIUM=<path to Chrome> node apps/mobile/e2e/real-tour.mjs [screenshot-dir]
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
const ok = (r) => { if (r.error) throw new Error(r.error.message); return r.data; };

/** A verified, fully onboarded Atria student, created through the same functions the app uses. */
async function student(tag, name) {
  const email = `tour-${tag}-${stamp}@bunk3d-test.example`, password = `Pw-${stamp}-${tag}-aA1!`;
  const u = ok(await admin.auth.admin.createUser({ email, password, email_confirm: true })).user;
  const c = createClient(url, key('anon'), { auth: { persistSession: false } });
  const session = ok(await c.auth.signInWithPassword({ email, password })).session;
  const campus = ok(await c.from('campuses').select('id').eq('slug', 'atria').single()).id;
  ok(await c.rpc('select_campus', { p_campus: campus }));
  ok(await admin.rpc('start_email_verification', { p_user: u.id, p_local: `tour.${tag}.${stamp}`, p_code: '123456' }));
  ok(await c.rpc('verify_email_code', { p_code: '123456' }));
  ok(await c.rpc('save_profile', { p_name: name, p_username: `t${tag}${stamp}`, p_degree: 'B.Tech', p_dept: 'CSE', p_year: '3rd', p_dob: '14 / 03 / 2005' }));
  ok(await c.rpc('save_interests', { p_interests: ['Coding', 'Startups', 'Memes'], p_goals: ['Find notes'] }));
  ok(await c.rpc('accept_guidelines'));
  return { id: u.id, session, client: c };
}

const created = [];
const browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
let bad = 0;
try {
  const me = await student('a', 'Tour Student'); created.push(me.id);
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 } });
  await ctx.addInitScript(([k, v]) => { if (!localStorage.getItem(k)) localStorage.setItem(k, v); }, [`sb-${ref}-auth-token`, JSON.stringify(me.session)]);
  const p = await ctx.newPage();
  let cur = '';
  const problems = new Map();
  const add = (m) => { if (/React DevTools/.test(m)) return; (problems.get(cur) ?? problems.set(cur, new Set()).get(cur)).add(m.slice(0, 220)); };
  p.on('pageerror', (e) => add('pageerror ' + e.message));
  p.on('console', (m) => ['error', 'warning'].includes(m.type()) && add(m.type() + ' ' + m.text()));
  p.on('response', async (r) => {
    if (r.status() >= 400 && r.url().includes('supabase.co')) {
      let body = ''; try { body = (await r.text()).slice(0, 140); } catch { /* gone */ }
      add(`http ${r.status()} ${new URL(r.url()).pathname} ${body}`);
    }
  });
  const routes = ['/tea', '/study', '/poppin', '/crew', '/discover', '/me', '/settings', '/notices', '/search', '/dms', '/gigs', '/my-work', '/swap', '/bag', '/fees', '/quests', '/clout', '/tasks', '/spark-prefs', '/spark-invites', '/location-share', '/blocked', '/timetable', '/attendance', '/deadlines', '/upload-note', '/post/new', '/post/photo', '/withdraw', '/history', '/portfolio', '/payout-setup', '/listing/new', '/mod'];
  await p.goto(BASE + '/', { timeout: 150000 }); await p.waitForTimeout(5000);
  for (const r of routes) {
    cur = r;
    await p.goto(BASE + r, { timeout: 90000 }).catch((e) => add('goto ' + e.message));
    await p.waitForTimeout(3500);
    const text = (await p.locator('body').innerText()).replace(/\s+/g, ' ');
    if (/That didn.t load/.test(text)) add('screen shows the error state');
    console.log(`${problems.has(r) ? 'FAIL' : 'ok  '} ${r.padEnd(16)} ${text.slice(0, 90)}`);
    if (out && ['/tea', '/study', '/poppin', '/crew', '/discover', '/gigs', '/dms', '/swap'].includes(r)) await p.screenshot({ path: `${out}/tour${r.replace('/', '-')}.png` });
  }
  for (const [r, set] of problems) { bad++; console.log(`\n${r}\n  ${[...set].slice(0, 4).join('\n  ')}`); }
  console.log(`\n${routes.length - bad}/${routes.length} screens clean`);
} finally {
  await browser.close();
  for (const id of created) await admin.auth.admin.deleteUser(id);
}
process.exit(bad ? 1 : 0);
