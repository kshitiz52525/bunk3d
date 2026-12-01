// Opens every detail screen (the ones with an id in the address) with real data on staging, then walks the
// profile, search, notices and settings screens. Fails on error states, console errors and failed backend calls.
//   CHROMIUM=<path to Chrome> node apps/mobile/e2e/real-deep.mjs [screenshot-dir]
// The app must be running with .env. Everything it creates is deleted at the end.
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

async function student(tag, name) {
  const email = `deep-${tag}-${stamp}@bunk3d-test.example`, password = `Pw-${stamp}-${tag}-aA1!`;
  const u = ok(await admin.auth.admin.createUser({ email, password, email_confirm: true })).user;
  const c = createClient(url, key('anon'), { auth: { persistSession: false } });
  const session = ok(await c.auth.signInWithPassword({ email, password })).session;
  const campus = ok(await c.from('campuses').select('id').eq('slug', 'atria').single()).id;
  ok(await c.rpc('select_campus', { p_campus: campus }));
  ok(await admin.rpc('start_email_verification', { p_user: u.id, p_local: `deep.${tag}.${stamp}`, p_code: '123456' }));
  ok(await c.rpc('verify_email_code', { p_code: '123456' }));
  ok(await c.rpc('save_profile', { p_name: name, p_username: `d${tag}${stamp}`, p_degree: 'B.Tech', p_dept: 'CSE', p_year: '3rd', p_dob: '14 / 03 / 2005' }));
  ok(await c.rpc('save_interests', { p_interests: ['Coding', 'Startups', 'Memes'], p_goals: ['Find notes'] }));
  ok(await c.rpc('accept_guidelines'));
  return { id: u.id, session, client: c, campus };
}

const created = [];
const results = [];
const check = (n, pass, x = '') => { results.push(pass); console.log(`${pass ? 'PASS' : 'FAIL'}  ${n}${x ? ' - ' + x : ''}`); };
let browser;
const problems = [];

try {
  const a = await student('a', 'Asha Deep'); created.push(a.id);
  const b = await student('b', 'Bala Deep'); created.push(b.id);
  const word = `quokka${stamp}`;
  const call = async (st, fn, args) => ok(await st.client.rpc(fn, args));
  /** Makes one thing for the walk. A failure is reported and the screens that need it are skipped. */
  const make = async (what, fn) => {
    try { return await fn(); } catch (e) { check(`set up ${what}`, false, e.message.slice(0, 160)); return null; }
  };

  const post = await make('a post', () => call(b, 'tea_create_post', { p_input: { scope: { type: 'campus', campusId: b.campus }, kind: 'text', topic: 'Random', body: `${word} sighting near the library`, anon: false } }));
  const clubs = ok(await a.client.rpc('list_my_campus_clubs'));
  const gdg = clubs.find((c) => c.name === 'GDG Atria');
  await call(a, 'set_club_membership', { p_club: gdg.id, p_join: true });
  await call(b, 'set_club_membership', { p_club: gdg.id, p_join: true });
  const chat = await make('a direct message', async () => {
    const id = await call(a, 'dm_open_chat', { p_user: b.id });
    await call(a, 'dm_send_message', { p_chat: id, p_text: 'hello from the deep walk' });
    return id;
  });
  const squad = await make('a squad', () => call(a, 'create_squad', { p_name: 'Deep squad' }));
  const listing = await make('a listing', () => call(b, 'hustle_create_listing', { p_title: `${word} lamp`, p_price_paise: 30000, p_negotiable: true, p_condition: 'Good', p_category: 'Hostel', p_description: 'Works', p_photo_count: 0 }));
  const events = ok(await admin.from('events').select('id, title, price_paise, team_event, starts_at').eq('campus_id', a.campus).eq('seed', true));
  const gigs = ok(await admin.from('gigs').select('id, title').eq('seed', true).order('title'));
  const subject = ok(await admin.from('subjects').select('id').eq('campus_id', a.campus).limit(1))[0];
  const spot = ok(await admin.from('spots').select('id').eq('campus_id', a.campus).limit(1))[0];
  const community = ok(await admin.from('communities').select('id').limit(1))[0];
  const gigId = gigs[0]?.id;
  await make('Discover on', () => call(a, 'spark_prefs_update', { p_patch: { discoverOn: true } }));
  const meetup = await make('a meetup', () => call(a, 'create_meetup', { p_title: 'Chess at the canteen', p_spot: spot.id, p_starts_at: new Date(Date.now() + 86400000).toISOString(), p_duration_hours: 1, p_visibility: 'campus', p_max: 4 }));
  const work = await make('a picked gig application', async () => {
    const r = await call(a, 'hustle_apply', { p_gig: gigId, p_pitch: 'I have run campus stalls before and can post reels.', p_portfolio: [], p_availability: 'yes', p_scope_accepted: true });
    ok(await admin.from('applications').update({ status: 'in_progress', selected_at: new Date().toISOString() }).eq('id', r.id).select());
    return r.id;
  });

  browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 } });
  await ctx.addInitScript(([k, v]) => { if (!localStorage.getItem(k)) localStorage.setItem(k, v); }, [`sb-${ref}-auth-token`, JSON.stringify(a.session)]);
  const p = await ctx.newPage();
  p.on('pageerror', (e) => problems.push('pageerror ' + e.message.slice(0, 200)));
  p.on('console', (m) => ['error', 'warning'].includes(m.type()) && !/React DevTools/.test(m.text()) && problems.push(m.text().slice(0, 200)));
  p.on('response', async (r) => {
    if (r.status() >= 400 && r.url().includes('supabase.co')) {
      let body = ''; try { body = (await r.text()).slice(0, 160); } catch { /* gone */ }
      problems.push(`http ${r.status()} ${new URL(r.url()).pathname} ${body}`);
    }
  });
  const body = async () => (await p.locator('body').innerText()).replace(/\s+/g, ' ');
  const see = (t) => p.getByText(t).filter({ visible: true }).first().waitFor({ timeout: 20000 });
  const visit = async (path, expect) => {
    const before = problems.length;
    await p.goto(BASE + path, { timeout: 150000 });
    await p.waitForTimeout(3500);
    let why = '';
    if (expect) await see(expect).catch(() => { why = `missing "${expect}"`; });
    const text = await body();
    if (/That didn.t load|Unmatched Route|Not found/i.test(text)) why = 'error state: ' + text.slice(0, 100);
    const mine = problems.slice(before);
    if (mine.length) why = [why, ...new Set(mine)].filter(Boolean).slice(0, 3).join(' | ');
    check(path.replace(/[0-9a-f]{8}-[0-9a-f-]{27}/g, ':id'), !why, why);
    if (out) await p.screenshot({ path: `${out}/deep${path.split('?')[0].replace(/\/[0-9a-f]{8}-[0-9a-f-]{27}/g, '-x').replace(/\//g, '-')}.png` });
  };

  const id = post?.post?.id ?? post?.id ?? post?.postId;
  if (!id) check('set up a post: id returned', false, JSON.stringify(post));
  else {
    await visit(`/post/${id}`, word);
    await visit(`/report?targetKind=post&targetId=${id}`);
  }
  await visit(`/club/${gdg.id}`, 'GDG Atria');
  await visit(`/club-chat/${gdg.id}?channel=general`);
  if (chat) await visit(`/chat/${chat}`, 'hello from the deep walk');
  if (squad) await visit(`/squad/${squad}`, 'Deep squad');
  if (listing) await visit(`/listing/${listing.id}`, `${word} lamp`);
  for (const e of events) {
    await visit(`/event/${e.id}`, e.title);
    if (e.price_paise) await visit(`/checkout/${e.id}`);
    if (e.team_event) await visit(`/team/${e.id}`);
    if (new Date(e.starts_at) < new Date()) await visit(`/results/${e.id}`);
  }
  if (gigId) { await visit(`/gig/${gigId}`, gigs[0].title); await visit(`/gig/${gigs[1].id}/apply`); }
  if (work) { await visit(`/work/${work}`); await visit(`/work/${work}/proof`); await visit(`/work/${work}/dispute`); }
  if (subject) await visit(`/subject/${subject.id}`);
  if (spot) await visit(`/spot/${spot.id}`);
  if (meetup) await visit(`/meetup/${meetup}`, 'Chess at the canteen');
  await visit('/meetup/new');
  await visit('/shoot-your-shot');
  await visit('/mode-switch');
  if (community) await visit(`/community/${community.id}`);

  // Profile, notices, search and settings (the You screens).
  await visit('/me', 'Asha Deep');
  await visit(`/u/${b.id}`, 'Bala Deep');
  await see(`${word} sighting near the library`);
  await p.getByRole('button', { name: 'Message', exact: true }).click();
  await p.waitForURL('**/chat/**', { timeout: 20000 }).then(() => check('profile "Message" opens that chat', p.url().includes(chat)), () => check('profile "Message" opens that chat', false, p.url()));
  await p.getByRole('button', { name: 'Bala Deep’s profile' }).click();
  await p.waitForURL(`**/u/${b.id}`, { timeout: 20000 }).then(() => check('chat header opens the profile', true), () => check('chat header opens the profile', false, p.url()));
  if (listing) {
    await p.goto(`${BASE}/listing/${listing.id}`); await p.waitForTimeout(3000);
    await p.getByRole('button', { name: 'Chat to buy' }).click();
    await p.waitForURL('**/chat/**', { timeout: 20000 }).then(() => check('"Chat to buy" opens a chat with the seller', true), () => check('"Chat to buy" opens a chat with the seller', false, p.url()));
  }

  await p.goto(BASE + '/search'); await p.waitForTimeout(2500);
  await p.getByLabel('Search posts, notes, events, clubs').fill(word);
  await see(`#Random`);
  await p.getByRole('button', { name: /sighting near the library/ }).click();
  await p.waitForURL('**/post/**', { timeout: 20000 });
  await see('sighting near the library');
  check('search finds a real post and opens it', true);

  await visit('/notices');
  const mark = p.getByRole('button', { name: 'Mark all read' });
  if (await mark.count()) {
    await mark.click(); await p.waitForTimeout(3000);
    check('"Mark all read" is saved', ok(await a.client.rpc('you_unread_notices')) === 0);
  }

  await visit('/settings', 'Replies to my posts');
  await p.getByRole('switch', { name: 'Replies to my posts' }).click(); await p.waitForTimeout(2500);
  await p.reload(); await p.waitForTimeout(3500);
  check('a settings switch survives a reload', ok(await a.client.rpc('you_settings')).notifications.replies === false);

  await call(a, 'tea_create_post', { p_input: { scope: { type: 'campus', campusId: a.campus }, kind: 'text', topic: 'Random', body: 'my own profile post', anon: false } });
  await visit('/me', 'my own profile post');
  await p.getByText('my own profile post').filter({ visible: true }).first().click();
  await p.waitForURL('**/post/**', { timeout: 20000 }).then(() => check('my post opens from my profile', true), () => check('my post opens from my profile', false, p.url()));
} catch (e) {
  check('run completed', false, String(e.message).split('\n').slice(0, 3).join(' '));
} finally {
  await browser?.close();
  for (const id of created) await admin.auth.admin.deleteUser(id);
}
const failed = results.filter((r) => !r).length;
console.log(`\n${results.length - failed}/${results.length} passed`);
process.exit(failed ? 1 : 0);
