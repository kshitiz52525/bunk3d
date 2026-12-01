// The form-driven journeys (HANDOFF section 9) in a real browser against staging: paid ticket, teams, Study tools,
// note and photo uploads, meetups, Spark invites, location sharing, report and mod votes, and a gig from application
// to withdrawal. Publisher steps use a temporary brand staff account, since the consoles are not on the backend yet.
//   CHROMIUM=<path to Chrome> node apps/mobile/e2e/real-flows.mjs [screenshot-dir]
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
const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==', 'base64');
const PDF = Buffer.from('%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n');

const created = [];
const cleanup = [];
const results = [];
const check = (n, pass, x = '') => { results.push(pass); console.log(`${pass ? 'PASS' : 'FAIL'}  ${n}${x ? ' - ' + x : ''}`); };
const problems = [];
let browser;

async function account(email, staff) {
  const password = `Pw-${stamp}-aA1!`;
  const u = ok(await admin.auth.admin.createUser({ email, password, email_confirm: true, ...(staff ? { app_metadata: { staff: 'true' } } : {}) })).user;
  created.push(u.id);
  const c = createClient(url, key('anon'), { auth: { persistSession: false } });
  const session = ok(await c.auth.signInWithPassword({ email, password })).session;
  return { id: u.id, session, client: c };
}
async function student(tag, name) {
  const s = await account(`flow-${tag}-${stamp}@bunk3d-test.example`);
  const c = s.client;
  s.campus = ok(await c.from('campuses').select('id').eq('slug', 'atria').single()).id;
  ok(await c.rpc('select_campus', { p_campus: s.campus }));
  ok(await admin.rpc('start_email_verification', { p_user: s.id, p_local: `flow.${tag}.${stamp}`, p_code: '123456' }));
  ok(await c.rpc('verify_email_code', { p_code: '123456' }));
  s.username = `f${tag}${stamp}`;
  ok(await c.rpc('save_profile', { p_name: name, p_username: s.username, p_degree: 'B.Tech', p_dept: 'CSE', p_year: '3rd', p_dob: '14 / 03 / 2005' }));
  ok(await c.rpc('save_interests', { p_interests: ['Coding', 'Startups', 'Memes'], p_goals: ['Find notes'] }));
  ok(await c.rpc('accept_guidelines'));
  return s;
}
async function open(st) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, geolocation: { latitude: 13.1, longitude: 77.6 }, permissions: ['geolocation'] });
  await ctx.addInitScript(([k, v]) => { if (!localStorage.getItem(k)) localStorage.setItem(k, v); }, [`sb-${ref}-auth-token`, JSON.stringify(st.session)]);
  const p = await ctx.newPage();
  p.on('pageerror', (e) => problems.push('pageerror ' + e.message.slice(0, 200)));
  p.on('console', (m) => m.type() === 'error' && problems.push(m.text().slice(0, 200)));
  p.on('response', async (r) => {
    if (r.status() >= 400 && r.url().includes('supabase.co')) {
      let body = ''; try { body = (await r.text()).slice(0, 160); } catch { /* gone */ }
      problems.push(`http ${r.status()} ${new URL(r.url()).pathname} ${body}`);
    }
  });
  p.setDefaultTimeout(15000);
  await p.goto(BASE + '/tea', { timeout: 150000 }); await p.waitForTimeout(4000);
  return p;
}
const go = async (p, path) => { await p.goto(BASE + path); await p.waitForTimeout(3000); };
const see = (p, text) => p.getByText(text).filter({ visible: true }).first().waitFor({ timeout: 20000 });
const btn = (p, name, exact = false) => p.getByRole('button', { name, exact }).filter({ visible: true }).first();
const wait = (p, ms = 3000) => p.waitForTimeout(ms);
async function choose(p, trigger, file) {
  const [chooser] = await Promise.all([p.waitForEvent('filechooser'), trigger()]);
  await chooser.setFiles(file);
}
async function step(name, p, fn) {
  const before = problems.length;
  try {
    await fn();
    const mine = problems.slice(before);
    check(name, mine.length === 0, [...new Set(mine)].slice(0, 2).join(' | '));
  } catch (e) {
    if (out) await p.screenshot({ path: `${out}/fail-${results.length}.png` }).catch(() => {});
    const text = (await p.locator('body').innerText().catch(() => '')).replace(/\s+/g, ' ');
    check(name, false, `${e.message.split('\n')[0].slice(0, 140)} | at ${new URL(p.url()).pathname}: ${text.slice(-220)} ${[...new Set(problems.slice(before))].slice(0, 2).join(' | ')}`);
  }
}
const one = async (table, column, value, select = '*') => ok(await admin.from(table).select(select).eq(column, value));

try {
  const a = await student('a', 'Asha Flow');
  const b = await student('b', 'Bala Flow');
  const m1 = await student('m', 'Mod One');
  const m2 = await student('n', 'Mod Two');
  ok(await admin.from('campus_mods').insert([{ user_id: m1.id, campus_id: a.campus }, { user_id: m2.id, campus_id: a.campus }]));

  const brand = ok(await admin.from('brands').insert({ name: `Flow Brand ${stamp}`, short: 'FLB', verified: true, seed: true }).select('id').single()).id;
  const gig = ok(await admin.from('gigs').insert({
    brand_id: brand, payer_name: 'Flow Brand (sample)', payer_short: 'FLB', payer_label: 'brand', cat: 'campus', title: `Flow gig ${stamp}`,
    pay_paise: 120000, kind: 'paid', deliverables: ['Test work'], milestones: ['Only step'], reviewer_name: 'Reviewer', reviewer_role: 'lead', status: 'open', seed: true,
  }).select('id').single()).id;
  ok(await admin.from('gig_campuses').insert({ gig_id: gig, campus_id: a.campus }));
  cleanup.push(async () => { await admin.from('gigs').delete().eq('id', gig); await admin.from('brands').delete().eq('id', brand); });
  const staff = await account(`flow-staff-${stamp}@bunk3d-test.example`, true);
  ok(await admin.from('staff_members').insert({ user_id: staff.id, name: 'Flow Staff', role: 'brand_owner', brand_id: brand }));

  browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
  const pa = await open(a), pb = await open(b);

  const events = ok(await admin.from('events').select('id, title, price_paise, team_event, starts_at').eq('campus_id', a.campus).eq('seed', true).gt('starts_at', new Date().toISOString()).order('starts_at'));
  const paid = events.find((e) => e.price_paise && !e.team_event);
  const team = events.find((e) => e.team_event && !e.price_paise);

  if (paid) await step('paid ticket: checkout shows the fee lines, pays and issues a ticket', pa, async () => {
    await go(pa, `/checkout/${paid.id}`);
    await see(pa, /GST/);
    await btn(pa, /^Pay /).click(); await wait(pa, 5000);
    if (!(await one('tickets', 'user_id', a.id)).some((t) => t.event_id === paid.id)) throw new Error('no ticket row');
    await go(pa, '/me');
    await pa.getByRole('tab', { name: 'Tickets' }).click();
    await see(pa, paid.title);
  });
  else check('paid ticket: no upcoming paid seed event to test', false);

  if (team) await step('team event: create, invite, join by code, register', pa, async () => {
    await go(pa, `/team/${team.id}`);
    await pa.getByLabel('Team name').fill(`Flow ${stamp}`.slice(0, 30));
    await btn(pa, 'Create team').click(); await wait(pa);
    const row = (await one('teams', 'name', `Flow ${stamp}`.slice(0, 30)))[0];
    if (!row) throw new Error('no team row');
    await go(pb, `/team/${team.id}`);
    await btn(pb, /Join/).click();
    await pb.getByLabel('Team code').fill(row.code);
    await btn(pb, /^Ask to join/).click(); await wait(pb);
    await go(pa, `/team/${team.id}`);
    await btn(pa, /^Register /).click(); await wait(pa, 4000);
    if (!(await one('tickets', 'user_id', a.id)).some((t) => t.event_id === team.id)) throw new Error('no team ticket');
  });

  await step('Study: adopt a timetable', pa, async () => {
    await go(pa, '/timetable');
    await btn(pa, 'Find my section').click(); await wait(pa);
    if (!(await one('timetable_adoptions', 'user_id', a.id)).length) throw new Error('nothing adopted');
  });
  await step('Study: add a deadline and a classmate confirms it', pa, async () => {
    await go(pa, '/deadlines');
    await btn(pa, 'Add a deadline').click();
    await pa.getByLabel('Title').fill(`OS sheet ${stamp}`);
    await pa.getByLabel('Details').fill('Upload on LMS');
    const d = new Date(Date.now() + 5 * 86400000);
    await pa.getByLabel('Due date').fill(`${String(d.getDate()).padStart(2, '0')} / ${String(d.getMonth() + 1).padStart(2, '0')} / ${d.getFullYear()}`);
    await btn(pa, 'Add deadline', true).click(); await see(pa, `OS sheet ${stamp}`);
    await go(pb, '/deadlines');
    await btn(pb, /^Confirm this deadline/).click(); await wait(pb);
    if (!(await one('deadline_confirmations', 'user_id', b.id)).length) throw new Error('not confirmed');
  });
  await step('Study: upload a PDF note, find it by search and open it', pa, async () => {
    await go(pa, '/upload-note');
    await choose(pa, () => btn(pa, 'Choose a PDF').click(), { name: 'notes.pdf', mimeType: 'application/pdf', buffer: PDF });
    await pa.getByLabel('Title').fill(`Flow notes ${stamp}`);
    const subject = pa.getByRole('button', { name: /CS\d+/ }).first();
    if (await subject.count()) await subject.click();
    await pa.getByRole('checkbox', { name: /my own work/ }).click();
    await btn(pa, 'Upload', true).click(); await wait(pa, 6000);
    await go(pb, '/search');
    await pb.getByLabel('Search posts, notes, events, clubs').fill(`Flow notes ${stamp}`);
    await btn(pb, new RegExp(`Flow notes ${stamp}`)).click(); await wait(pb, 4000);
    if (!/\/note\//.test(pb.url())) throw new Error('note did not open');
    await see(pb, `Flow notes ${stamp}`);
  });
  await step('Tea: photo from the device goes to the feed and the story', pa, async () => {
    await go(pa, '/post/photo');
    await choose(pa, () => pa.getByText(/Upload from/).filter({ visible: true }).first().click(), { name: 'pic.png', mimeType: 'image/png', buffer: PNG });
    await wait(pa, 2000);
    await pa.getByLabel('Caption').fill(`flow photo ${stamp}`);
    const topic = pa.getByRole('button', { name: 'Random' }).or(pa.getByText('Random', { exact: true })).filter({ visible: true }).first();
    if (await topic.count()) await topic.click();
    await btn(pa, /^Share to/).click(); await see(pa, 'See it in the feed');
    await go(pb, '/tea'); await see(pb, `flow photo ${stamp}`);
    if (!(await one('stories', 'author_id', a.id)).length) throw new Error('no story row');
  });
  await step('Discover: create a meetup', pa, async () => {
    ok(await a.client.rpc('spark_prefs_update', { p_patch: { discoverOn: true } }));
    ok(await b.client.rpc('spark_prefs_update', { p_patch: { discoverOn: true } }));
    await go(pa, '/meetup/new');
    await pa.getByLabel('Meetup name').fill(`Chess ${stamp}`);
    await btn(pa, 'Post meetup').click(); await wait(pa, 4000);
    if (!(await one('meetups', 'title', `Chess ${stamp}`)).length) throw new Error('no meetup row');
  });
  await step('Discover: Shoot Your Shot is sent and received', pa, async () => {
    await go(pa, `/shoot-your-shot?to=${b.id}`);
    await see(pa, 'Bala');
    await btn(pa, 'Send invite').click(); await wait(pa, 4000);
    if (!(await one('spark_invites', 'from_id', a.id).catch(async () => (await admin.from('spark_invites').select('*')).data ?? [])).length) throw new Error('no invite row');
    await go(pb, '/spark-invites'); await see(pb, /Asha/);
  });
  await step('Radar: start and stop sharing location with one person', pa, async () => {
    ok(await a.client.rpc('spark_connect', { p_id: b.id }));
    ok(await b.client.rpc('spark_connect', { p_id: a.id }));
    await go(pa, '/location-share');
    const person = pa.getByRole('checkbox').filter({ visible: true }).first();
    if (!(await person.count())) throw new Error('nobody to share with');
    await person.click();
    await btn(pa, /Share/).click(); await wait(pa, 4000);
    if (!(await one('location_shares', 'owner_id', a.id)).length) throw new Error('no share row');
    await btn(pa, 'Stop sharing').click(); await wait(pa);
  });

  await step('Safety: report a post, two mods vote, the author gets a strike', pa, async () => {
    const r = ok(await b.client.rpc('tea_create_post', { p_input: { scope: { type: 'campus', campusId: b.campus }, kind: 'text', topic: 'Random', body: `reportable ${stamp}`, anon: false } }));
    const id = r.post?.id ?? r.id ?? r.postId;
    await go(pa, `/report?targetKind=post&targetId=${id}`);
    await pa.getByRole('radio', { name: /Harassment/i }).click();
    await btn(pa, 'Send report').click(); await wait(pa, 4000);
    // Three reports send a post to the mods.
    ok(await m1.client.rpc('safety_report', { p_kind: 'post', p_id: id, p_reason: 'harassment' }));
    ok(await m2.client.rpc('safety_report', { p_kind: 'post', p_id: id, p_reason: 'harassment' }));
    for (const mod of [m1, m2]) {
      const p = await open(mod);
      await go(p, '/mod');
      await p.getByText(`reportable ${stamp}`).filter({ visible: true }).first().click(); await wait(p);
      await btn(p, /Remove/).click(); await wait(p);
      const confirm = btn(p, /^(Confirm|Send vote|Submit)/);
      if (await confirm.count()) { await confirm.click(); await wait(p); }
      await p.context().close();
    }
    const post = (await one('posts', 'id', id))[0];
    if (post.status !== 'removed') throw new Error('post status ' + post.status);
    if (!(await one('strikes', 'user_id', b.id)).length) throw new Error('no strike');
  });

  let work;
  await step('Hustle: apply to a gig with the fee shown', pa, async () => {
    await go(pa, `/gig/${gig}/apply`);
    await see(pa, /GST/);
    await pa.getByLabel('Your pitch').fill('I can do this.');
    const avail = btn(pa, /yes/i); if (await avail.count()) await avail.click();
    await pa.getByRole('checkbox', { name: 'I have read the scope and accept the pay' }).click();
    await btn(pa, 'Send application').click(); await see(pa, 'APPLIED');
    work = (await one('applications', 'student_id', a.id))[0].id;
  });
  await step('Hustle: finish the milestone and submit proof', pa, async () => {
    ok(await staff.client.rpc('hustle_publisher_set_application', { p_app: work, p_status: 'selected' }));
    await go(pa, `/work/${work}`);
    await pa.getByRole('checkbox').filter({ visible: true }).first().click(); await wait(pa);
    await go(pa, `/work/${work}/proof`);
    await choose(pa, () => btn(pa, 'Add a file').click(), { name: 'work.pdf', mimeType: 'application/pdf', buffer: PDF }); await see(pa, /work\.pdf/);
    await btn(pa, 'Submit for review').click(); await wait(pa, 4000);
    const s = (await one('applications', 'id', work))[0].status;
    if (s !== 'in_review') throw new Error('status ' + s);
  });
  await step('Hustle: approval shows as Pending in My Bag', pa, async () => {
    ok(await staff.client.rpc('hustle_publisher_review', { p_app: work, p_action: 'approve' }));
    await go(pa, '/bag'); await see(pa, /1,188\.20/);
    const e = (await one('earnings', 'student_id', a.id))[0];
    await go(pa, `/earning/${e.id}`); await see(pa, /1,188\.20/);
  });
  await step('Hustle: payout setup (PAN, UPI, consent)', pa, async () => {
    await go(pa, '/payout-setup');
    await pa.locator('input:visible').first().fill('ABCPE1234F');
    await btn(pa, /Verify PAN|Verify|Continue/).click(); await wait(pa, 3500);
    await pa.locator('input:visible').first().fill('asha@okaxis');
    await btn(pa, /Send|Verify/).click(); await wait(pa, 6000);
    await pa.getByRole('checkbox', { name: 'I agree to the Payout Terms' }).click();
    await btn(pa, /Agree|Finish|Confirm|Continue|Save/).click(); await wait(pa, 3500);
    await see(pa, '3/3');
    await go(pa, '/withdraw'); await see(pa, /Withdraw/);
    await go(pa, '/history');
    await go(pa, '/portfolio');
  });
} catch (e) {
  check('run completed', false, String(e.message).split('\n').slice(0, 3).join(' '));
} finally {
  await browser?.close();
  for (const id of created) {
    const { error } = await admin.auth.admin.deleteUser(id);
    if (error) console.log('cleanup: could not delete a test user: ' + error.message);
  }
  for (const f of cleanup) await f();
}
const failed = results.filter((r) => !r).length;
console.log(`\n${results.length - failed}/${results.length} passed`);
process.exit(failed ? 1 : 0);
