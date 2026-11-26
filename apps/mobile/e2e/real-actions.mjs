// Two throwaway students use the app through its UI against the REAL staging backend: post, see it, vote, comment,
// RSVP, join a club, and message each other. Start the app with .env present first.
//   CHROMIUM=<path to Chrome> node apps/mobile/e2e/real-actions.mjs [screenshot-dir]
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
const results = [];
const problems = new Set();

async function open(st) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 } });
  await ctx.addInitScript(([k, v]) => { if (!localStorage.getItem(k)) localStorage.setItem(k, v); }, [`sb-${ref}-auth-token`, JSON.stringify(st.session)]);
  const p = await ctx.newPage();
  p.on('pageerror', (e) => problems.add('pageerror ' + e.message.slice(0, 200)));
  p.on('console', (m) => ['error'].includes(m.type()) && problems.add(m.text().slice(0, 200)));
  p.on('response', async (r) => { if (r.status() >= 400 && r.url().includes('supabase.co')) { let b = ''; try { b = (await r.text()).slice(0, 160); } catch { /* gone */ } problems.add(`http ${r.status()} ${new URL(r.url()).pathname} ${b}`); } });
  await p.goto(BASE + '/tea', { timeout: 150000 }); await p.waitForTimeout(4000);
  return p;
}
async function step(name, fn) {
  try { await fn(); results.push(true); console.log('PASS  ' + name); }
  catch (e) { results.push(false); console.log('FAIL  ' + name + ' — ' + e.message.split('\n')[0].slice(0, 200)); }
}
const go = async (p, path) => { await p.goto(BASE + path); await p.waitForTimeout(3000); };
// Only visible matches: screens lower in the stack stay in the page but hidden.
const see = (p, text) => p.getByText(text).filter({ visible: true }).first().waitFor({ timeout: 20000 });

try {
  const a = await student('a', 'Asha Tour'); created.push(a.id);
  const b = await student('b', 'Bala Tour'); created.push(b.id);
  const pa = await open(a), pb = await open(b);
  const text = `Library wifi test ${stamp}`;

  await step('A posts a text post in Tea', async () => {
    await go(pa, '/post/new');
    await pa.getByLabel('Post text').fill(text);
    const topic = pa.getByRole('button', { name: /Random/ }).first();
    if (await topic.count()) await topic.click();
    await pa.getByRole('button', { name: 'Post', exact: true }).click();
    await pa.waitForTimeout(3000);
    const { data } = await a.client.rpc('tea_get_feed', {}).then((r) => r, () => ({ data: null }));
    void data;
    await go(pa, '/tea'); await see(pa, text);
  });
  await step('B sees the post and upvotes it', async () => {
    await go(pb, '/tea'); await see(pb, text);
    await pb.getByRole('button', { name: 'Upvote', exact: true }).first().click();
    await pb.waitForTimeout(2500);
    const v = ok(await admin.from('post_votes').select('*').eq('user_id', b.id));
    if (v.length !== 1) throw new Error('expected one vote row, got ' + v.length);
  });
  await step('B comments and A reads the comment', async () => {
    await pb.getByRole('button', { name: 'Open post' }).first().click(); await pb.waitForTimeout(2500);
    await pb.getByLabel('Write a reply').fill(`Same here ${stamp}`);
    await pb.getByRole('button', { name: 'Send reply' }).click();
    await see(pb, `Same here ${stamp}`);
    await go(pa, '/tea'); await pa.getByRole('button', { name: 'Open post' }).first().click();
    await see(pa, `Same here ${stamp}`);
  });
  await step('A RSVPs to a seeded event and gets a ticket', async () => {
    const ev = ok(await admin.from('events').select('id, title').eq('seed', true).gt('starts_at', new Date().toISOString()).is('price_paise', null).order('starts_at').limit(1))[0];
    if (!ev) throw new Error('no free upcoming seed event');
    await go(pa, `/event/${ev.id}`);
    await pa.getByRole('button', { name: /I.m going/ }).click(); await pa.waitForTimeout(3500);
    const t = ok(await admin.from('tickets').select('id').eq('user_id', a.id));
    if (!t.length) throw new Error('no ticket row');
    await go(pa, `/ticket/${ev.id}`); await see(pa, ev.title);
  });
  await step('both join GDG from Crew', async () => {
    for (const [p, st] of [[pa, a], [pb, b]]) {
      await go(p, '/crew');
      await p.getByRole('button', { name: /^Join/ }).first().click(); await p.waitForTimeout(3000);
      const m = ok(await admin.from('club_members').select('state').eq('user_id', st.id));
      if (!m.length) throw new Error('no membership row');
    }
  });
  await step('A opens a club channel and sends a message', async () => {
    const m = ok(await admin.from('club_members').select('club_id').eq('user_id', a.id).eq('state', 'joined'))[0];
    await go(pa, `/club-chat/${m.club_id}?channel=general`);
    await pa.locator('input, textarea').last().fill(`hello club ${stamp}`);
    await pa.keyboard.press('Enter');
    const send = pa.getByRole('button', { name: /^Send/ }); if (await send.count()) await send.last().click().catch(() => {});
    await see(pa, `hello club ${stamp}`);
  });
  await step('A sends B a direct message and B receives it', async () => {
    const chat = await a.client.rpc('dm_open_chat', { p_user: b.id });
    if (chat.error) throw new Error('dm_open_chat: ' + chat.error.message);
    await go(pa, '/dms');
    await pa.getByRole('button', { name: 'New message' }).first().click(); await pa.waitForTimeout(2500);
    await pa.getByText('Bala Tour').first().click(); await pa.waitForTimeout(2500);
    await pa.locator('input, textarea').last().fill(`coffee after lab ${stamp}`);
    await pa.getByRole('button', { name: /^Send/ }).last().click();
    await see(pa, `coffee after lab ${stamp}`);
    await go(pb, '/dms'); await see(pb, `coffee after lab ${stamp}`);
  });
  await step('A turns Discover on', async () => {
    await go(pa, '/discover');
    await pa.getByRole('button', { name: /turn on|switch on|turn Discover on/i }).first().click(); await pa.waitForTimeout(3000);
    const pref = ok(await admin.from('spark_prefs').select('discover_on').eq('user_id', a.id));
    if (!pref[0]?.discover_on) throw new Error('discover_on not saved');
  });
  await step('A lists something on Swap and B sees it', async () => {
    await go(pa, '/listing/new');
    await pa.getByLabel('What are you selling').fill(`Drafting table ${stamp}`);
    await pa.getByLabel('Price').fill('450');
    const meet = pa.getByLabel(/meet|spot|where/i); if (await meet.count()) await meet.first().fill('Library gate');
    const desc = pa.getByLabel(/descri|details/i); if (await desc.count()) await desc.first().fill('Good condition');
    await pa.getByRole('button', { name: /^(List|Post)/ }).last().click(); await pa.waitForTimeout(3500);
    await go(pb, '/swap'); await see(pb, `Drafting table ${stamp}`);
  });
  if (process.argv[2]) { await go(pb, '/tea'); await pb.screenshot({ path: `${process.argv[2]}/actions-tea-b.png` }); }
} finally {
  await browser.close();
  for (const id of created) await admin.auth.admin.deleteUser(id);
}
const failed = results.filter((r) => !r).length;
if (problems.size) console.log('\nBackend/console problems:\n  ' + [...problems].slice(0, 15).join('\n  '));
console.log(`\n${results.length - failed}/${results.length} passed`);
process.exit(failed ? 1 : 0);
