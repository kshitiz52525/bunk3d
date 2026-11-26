import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { createSupabaseIdentity } from '../src/supabase/identity';
import type { IdentityApi } from '../src/contract';

const URL = process.env.SUPABASE_URL!;
const ANON = process.env.SUPABASE_ANON_KEY!;
const SERVICE = process.env.SUPABASE_SERVICE_ROLE_KEY!;
if (!URL || !ANON || !SERVICE) throw new Error('Run through packages/db/live.mjs (needs SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY)');

const stamp = Date.now().toString(36);
const admin = createClient(URL, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });
const created: string[] = [];
const uploaded: string[] = [];

async function newStudent(tag: string): Promise<{ api: IdentityApi; client: SupabaseClient; id: string }> {
  const email = `live-${tag}-${stamp}@bunk3d-test.example`;
  const password = `Pw-${stamp}-${tag}-aA1!`;
  const { data, error } = await admin.auth.admin.createUser({ email, password, email_confirm: true });
  if (error) throw error;
  created.push(data.user.id);
  const client = createClient(URL, ANON, { auth: { persistSession: false, autoRefreshToken: false } });
  const { error: e2 } = await client.auth.signInWithPassword({ email, password });
  if (e2) throw e2;
  const api = createSupabaseIdentity({ client, oauthRedirectTo: 'http://localhost/auth' });
  await api.auth.ready();
  return { api, client, id: data.user.id };
}

afterAll(async () => {
  if (uploaded.length) await admin.storage.from('id-photos').remove(uploaded);
  for (const id of created) await admin.auth.admin.deleteUser(id); // cascades to every row we created
  const { count } = await admin.from('users').select('*', { count: 'exact', head: true }).in('id', created);
  expect(count).toBe(0);
});

describe('public campus list (no sign-in)', () => {
  it('lists live campuses and filters by name', async () => {
    const anon = createClient(URL, ANON, { auth: { persistSession: false } });
    const api = createSupabaseIdentity({ client: anon, oauthRedirectTo: 'http://localhost/auth' });
    await api.auth.ready();
    const all = await api.campuses.listLive('');
    expect(all.map((c) => c.name)).toEqual(expect.arrayContaining(['Atria University', 'Christ University']));
    const atria = all.find((c) => c.name === 'Atria University')!;
    expect(atria).toMatchObject({ verifyMethod: 'email', emailDomain: 'atriauniversity.edu.in', short: 'AU' });
    expect((await api.campuses.listLive('christ')).map((c) => c.short)).toEqual(['CU']);
    expect(await api.campuses.listLive('no such college')).toEqual([]);
    expect(await api.campuses.listLive('%')).toEqual([]); // wildcards are escaped
  });
  it('does not let anonymous users read private tables', async () => {
    const anon = createClient(URL, ANON, { auth: { persistSession: false } });
    expect((await anon.from('users').select('*')).error).toBeTruthy();
    expect((await anon.from('profiles').select('*')).error).toBeTruthy();
    expect((await anon.rpc('select_campus', { p_campus: '00000000-0000-0000-0000-000000000000' })).error).toBeTruthy();
  });
  it('the email code function refuses callers who are not signed in', async () => {
    const anon = createClient(URL, ANON, { auth: { persistSession: false } });
    const r = await anon.functions.invoke('send-college-email-code', { body: { local: 'x' } });
    expect(r.error).toBeTruthy();
  });
  it('the photo purge function refuses callers without the cron secret', async () => {
    const res = await fetch(`${URL}/functions/v1/purge-id-photos`, { method: 'POST', headers: { Authorization: `Bearer ${ANON}` } });
    expect(res.status).toBe(403);
  });
});

describe('email verification path, full onboarding', () => {
  let a: Awaited<ReturnType<typeof newStudent>>;
  let atriaId: string;
  beforeAll(async () => { a = await newStudent('a'); });

  it('a new account starts at the college step', () => {
    expect(a.api.auth.getSession()).toMatchObject({ onboarding: 'college', verified: 'unverified', campusId: null, wave: 1 });
  });
  it('choosing a campus moves to verification', async () => {
    atriaId = (await a.api.campuses.listLive('atria'))[0].id;
    await a.api.campuses.select(atriaId);
    expect(a.api.auth.getSession()).toMatchObject({ onboarding: 'verify', campusId: atriaId });
  });
  it('sends a college email code and rejects a wrong one', async () => {
    expect(await a.api.verification.sendEmailCode(`live.${stamp}`)).toEqual({ ok: true });
    expect(await a.api.verification.verifyEmailCode('000000')).toEqual({ ok: false, reason: 'wrong' });
  });
  it('the right code verifies the student', async () => {
    expect(await a.api.verification.verifyEmailCode('123456')).toEqual({ ok: true });
    expect(a.api.auth.getSession()).toMatchObject({ verified: 'verified', onboarding: 'profile' });
  });
  it('a used code cannot be reused', async () => {
    expect(await a.api.verification.verifyEmailCode('123456')).toEqual({ ok: false, reason: 'expired' });
  });
  it('under 18 is refused and nothing is kept', async () => {
    const r = await a.api.onboarding.saveProfile({ name: 'Kid Test', username: `kid${stamp}`, degree: 'B.Tech', dept: 'CSE', year: '1st', dob: '01 / 01 / 2015' });
    expect(r).toEqual({ ok: false, reason: 'underage' });
    expect((await a.api.onboarding.getDraft()).profile).toEqual({});
  });
  it('a bad date is invalid', async () => {
    expect(await a.api.onboarding.saveProfile({ name: 'Test Student', username: `ts${stamp}`, degree: 'B.Tech', dept: 'CSE', year: '3rd', dob: '31 / 02 / 2005' })).toEqual({ ok: false, reason: 'invalid' });
  });
  it('checks usernames', async () => {
    expect(await a.api.onboarding.isUsernameFree('admin')).toBe(false);
    expect(await a.api.onboarding.isUsernameFree(`free${stamp}`)).toBe(true);
  });
  it('saves an adult profile and the draft reads it back without the date of birth', async () => {
    const input = { name: 'Test Student', username: `ts${stamp}`, degree: 'B.Tech', dept: 'CSE', year: '3rd', dob: '14 / 03 / 2005' };
    expect(await a.api.onboarding.saveProfile(input)).toEqual({ ok: true });
    const draft = await a.api.onboarding.getDraft();
    expect(draft.profile).toMatchObject({ name: 'Test Student', username: `ts${stamp}`, dept: 'CSE' });
    expect(JSON.stringify(draft)).not.toContain('2005');
    expect(a.api.auth.getSession()?.onboarding).toBe('interests');
    expect(await a.api.onboarding.isUsernameFree(`ts${stamp}`)).toBe(false);
  });
  it('validates and saves interests and goals', async () => {
    await expect(a.api.onboarding.saveInterests(['Coding'], ['Find notes'])).rejects.toThrow();
    await a.api.onboarding.saveInterests(['Coding', 'Startups', 'Cricket', 'Memes'], ['Find notes', 'Make friends']);
    expect(a.api.auth.getSession()?.onboarding).toBe('clubs');
    const d = await a.api.onboarding.getDraft();
    expect(d.interests).toHaveLength(4);
    expect(d.goals).toEqual(['Find notes', 'Make friends']);
  });
  it('lists clubs for the campus and joins them', async () => {
    const clubs = await a.api.onboarding.listClubs();
    expect(clubs.map((c) => c.name).sort()).toEqual(['CUBS Sports', 'E-Cell Atria', 'GDG Atria', 'Robotics Society']);
    const gdg = clubs.find((c) => c.short === 'GDG')!;
    const robo = clubs.find((c) => c.short === 'RBX')!;
    expect(robo.join).toBe('approval');
    expect(await a.api.onboarding.setClubMembership(gdg.id, true)).toBe('joined');
    expect(await a.api.onboarding.setClubMembership(robo.id, true)).toBe('pending');
    const draft = await a.api.onboarding.getDraft();
    expect(draft.clubs).toEqual({ [gdg.id]: 'joined', [robo.id]: 'pending' });
    expect((await a.api.onboarding.listClubs()).find((c) => c.id === gdg.id)!.members).toBe(1);
    expect(await a.api.onboarding.setClubMembership(robo.id, false)).toBe('none');
  });
  it('saves notices and finishes onboarding', async () => {
    await a.api.onboarding.setFollowNotices(false);
    expect((await a.api.onboarding.getDraft()).followNotices).toBe(false);
    await a.api.onboarding.acceptGuidelines();
    expect(a.api.auth.getSession()).toMatchObject({ onboarding: 'done', verified: 'verified' });
  });
  it('joins the waitlist for a college that is not live', async () => {
    const w = await a.api.campuses.requestWaitlist(`Live Test College ${stamp}`);
    expect(w).toMatchObject({ count: 1, target: 25 });
  });
  it('signing out clears the session', async () => {
    let fired = 0;
    a.api.auth.subscribe(() => fired++);
    await a.api.auth.signOut();
    expect(a.api.auth.getSession()).toBeNull();
    expect(fired).toBeGreaterThan(0);
  });
});

describe('student ID path and isolation', () => {
  let b: Awaited<ReturnType<typeof newStudent>>;
  const png = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
  beforeAll(async () => { b = await newStudent('b'); });

  it('an ID-only campus does not offer college email codes', async () => {
    await b.api.campuses.select((await b.api.campuses.listLive('christ'))[0].id);
    await expect(b.api.verification.sendEmailCode('someone')).rejects.toThrow();
  });
  it('uploads the ID photo and becomes pending', async () => {
    expect(await b.api.verification.submitId({ uri: png, contentType: 'image/png' })).toEqual({ ok: true });
    expect(b.api.auth.getSession()).toMatchObject({ verified: 'pending', onboarding: 'profile' });
    const { data } = await admin.from('verifications').select('id_image_path, status').eq('user_id', b.id).single();
    expect(data?.status).toBe('pending');
    expect(data?.id_image_path?.startsWith(`${b.id}/`)).toBe(true);
    uploaded.push(data!.id_image_path!);
  });
  it('the student can see their verification status but never the photo path or the file', async () => {
    const own = await b.client.from('verifications').select('status').eq('user_id', b.id);
    expect(own.data).toEqual([{ status: 'pending' }]);
    expect((await b.client.from('verifications').select('id_image_path')).error).toBeTruthy();
    const { data: row } = await admin.from('verifications').select('id_image_path').eq('user_id', b.id).single();
    expect((await b.client.storage.from('id-photos').download(row!.id_image_path!)).error).toBeTruthy();
  });
  it('cannot upload into another student folder', async () => {
    const other = await b.client.storage.from('id-photos').upload(`${created[0]}/evil.png`, new Blob([new Uint8Array([1])], { type: 'image/png' }), { contentType: 'image/png' });
    expect(other.error).toBeTruthy();
  });
  it('cannot read or change another student account', async () => {
    const mine = await b.client.from('users').select('id');
    expect(mine.data).toEqual([{ id: b.id }]);
    expect((await b.client.from('users').update({ karma: 999 }).eq('id', b.id).select()).data ?? []).toEqual([]);
    const { data: karma } = await admin.from('users').select('karma').eq('id', b.id).single();
    expect(karma?.karma).toBe(0);
  });
  it('students cannot reach server-only functions', async () => {
    expect((await b.client.rpc('start_email_verification', { p_user: b.id, p_local: 'x', p_code: '1' })).error).toBeTruthy();
    expect((await b.client.rpc('id_photos_due_for_purge')).error).toBeTruthy();
    expect((await b.client.rpc('ops_decide_verification', { p_verification: '00000000-0000-0000-0000-000000000000', p_approve: true })).error).toBeTruthy();
  });
});
