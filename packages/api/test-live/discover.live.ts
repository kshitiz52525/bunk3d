import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { createSupabaseDiscover } from '../src/supabase/discover';
import type { DiscoverApi } from '../src/contract';

const URL = process.env.SUPABASE_URL!;
const ANON = process.env.SUPABASE_ANON_KEY!;
const SERVICE = process.env.SUPABASE_SERVICE_ROLE_KEY!;
if (!URL || !ANON || !SERVICE) throw new Error('Run through packages/db/live.mjs (needs SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY)');

const stamp = Date.now().toString(36);
const admin = createClient(URL, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });
const created: string[] = [];
let campusId = '';
let spotId = '';
const SPOT = `Live Test Spot ${stamp}`;
const EXACT = { lat: 13.06291, lng: 77.58701 };

type Student = { api: DiscoverApi; client: SupabaseClient; id: string };

const ok = <T,>(r: { data: T; error: { message: string } | null }): T => {
  if (r.error) throw new Error(r.error.message);
  return r.data;
};

/** A verified adult on the temporary campus. */
async function newStudent(tag: string, name: string): Promise<Student> {
  const email = `live-disc-${tag}-${stamp}@bunk3d-test.example`;
  const password = `Pw-${stamp}-${tag}-aA1!`;
  const { data, error } = await admin.auth.admin.createUser({ email, password, email_confirm: true });
  if (error) throw error;
  const id = data.user.id;
  created.push(id);
  ok(await admin.from('users').update({ campus_id: campusId, verified_status: 'verified', onboarding: 'done' }).eq('id', id));
  ok(await admin.from('profiles').insert({ user_id: id, campus_id: campusId, name, username: `ld${tag}${stamp}`, degree: 'B.Tech', dept: 'CSE', year: '2nd' }));
  ok(await admin.from('user_private').insert({ user_id: id, dob: '2004-01-01' }));
  const client = createClient(URL, ANON, { auth: { persistSession: false, autoRefreshToken: false } });
  const { error: e2 } = await client.auth.signInWithPassword({ email, password });
  if (e2) throw e2;
  return { api: createSupabaseDiscover({ client }), client, id };
}

let a: Student;
let b: Student;
let c: Student;

beforeAll(async () => {
  campusId = ok(await admin.from('campuses').insert({
    slug: `live-disc-${stamp}`, short: 'LDT', name: `Live Discover ${stamp}`, city: 'Bengaluru', verify_method: 'id', status: 'live', lat: 13.0612, lng: 77.5845,
  }).select('id').single())!.id;
  spotId = ok(await admin.from('spots').insert({
    campus_id: campusId, slug: `live-spot-${stamp}`, name: SPOT, category: 'Study', cat_label: 'Study spot', lat: 13.0617, lng: 77.5848, on_campus: true, busy_label: 'Quiet',
  }).select('id').single())!.id;
  ok(await admin.from('spot_tags').insert({ spot_id: spotId, label: 'Good wifi' }));
  a = await newStudent('a', 'Asha Live');
  b = await newStudent('b', 'Bilal Live');
  c = await newStudent('c', 'Chitra Live');
});

afterAll(async () => {
  for (const id of created) await admin.auth.admin.deleteUser(id); // cascades to every row these users made
  if (campusId) await admin.from('campuses').delete().eq('id', campusId); // cascades to spots and tags
  const { count } = await admin.from('users').select('*', { count: 'exact', head: true }).in('id', created);
  expect(count).toBe(0);
  const spots = await admin.from('spots').select('*', { count: 'exact', head: true }).eq('campus_id', campusId);
  expect(spots.count).toBe(0);
});

describe('spark', () => {
  it('is off by default, then switches on', async () => {
    expect(await a.api.sparkPrefs()).toMatchObject({ discoverOn: false, eligible: true, pausedUntil: null });
    expect(await a.api.sparkDeck('Friends')).toEqual([]);
    for (const s of [a, b, c]) expect((await s.api.updateSparkPrefs({ discoverOn: true })).discoverOn).toBe(true);
    expect((await a.api.sparkDeck('Friends')).map((x) => x.id).sort()).toEqual([b.id, c.id].sort());
  });
  it('mutual connect makes a share target; a pass is silent', async () => {
    await a.api.sparkConnect(b.id);
    expect(await a.api.shareTargets()).toEqual([]);
    await b.api.sparkConnect(a.id);
    expect((await a.api.shareTargets()).map((x) => x.id)).toEqual([b.id]);
    await a.api.sparkPass(c.id);
    expect(await a.api.sparkDeck('Friends')).toEqual([]);
    expect((await c.api.sparkDeck('Friends')).some((x) => x.id === a.id)).toBe(true);
  });
  it('invites: concrete, 3 a day, declines silent', async () => {
    const spots = await a.api.inviteSpots();
    expect(spots).toEqual([{ id: spotId, name: SPOT, meta: 'on campus · quiet' }]);
    expect(await a.api.sendInvite({ toId: c.id, plan: 'Chai run', spot: '', time: '' })).toEqual({ ok: false, reason: 'not_concrete' });
    const send = () => a.api.sendInvite({ toId: c.id, plan: 'Chai run', spot: SPOT, time: 'Today 5 PM' });
    for (const left of [2, 1, 0]) expect(await send()).toMatchObject({ ok: true, left });
    expect(await send()).toEqual({ ok: false, reason: 'limit' });
    expect((await a.api.inviteQuota()).left).toBe(0);
    const before = (await a.api.invites()).sent;
    const first = (await c.api.invites()).received[0];
    await c.api.respondInvite(first.id, 'decline');
    expect((await a.api.invites()).sent).toEqual(before);
    expect((await c.client.from('spark_invites').select('*')).error).toBeTruthy();
    expect((await b.api.invites()).received).toEqual([]);
  });
});

describe('radar and meetups', () => {
  let meetupId = '';
  it('spots, saves and tags', async () => {
    expect((await a.api.radar()).you).toBeNull();
    await a.api.saveSpot(spotId, true);
    await a.api.voteSpotTag(spotId, 'Good wifi', true);
    expect(await a.api.spot(spotId)).toMatchObject({ saved: true, hereNow: null, tags: [{ label: 'Good wifi', votes: 1, mine: true }] });
  });
  it('the exact spot goes only to the host and approved people, 1 hour before', async () => {
    meetupId = (await a.api.createMeetup({ title: 'Live meetup', spotId, startsAt: Date.now() + 3 * 3_600_000, durationHours: 2, visibility: 'campus', max: 5 })).id;
    expect((await a.api.meetup(meetupId)).exactSpot).toBe(SPOT);
    expect((await b.api.meetup(meetupId)).exactSpot).toBeUndefined();
    expect(await b.api.requestJoinMeetup(meetupId)).toEqual({ joinState: 'pending' });
    expect((await c.client.rpc('decide_meetup_join', { p_id: meetupId, p_user: b.id, p_approve: true })).error).toBeTruthy();
    ok(await a.client.rpc('decide_meetup_join', { p_id: meetupId, p_user: b.id, p_approve: true }));
    const early = await b.api.meetup(meetupId);
    expect(early).toMatchObject({ joinState: 'approved', chatOpen: true, going: 2 });
    expect(early.exactSpot).toBeUndefined();
    ok(await admin.from('meetups').update({ starts_at: new Date(Date.now() + 30 * 60_000).toISOString() }).eq('id', meetupId));
    expect((await b.api.meetup(meetupId)).exactSpot).toBe(SPOT);
    expect((await c.api.meetup(meetupId)).exactSpot).toBeUndefined();
  });
});

describe('location sharing', () => {
  const sharedWith = async (s: Student) => ok(await s.client.rpc('locations_shared_with_me')) as { ownerId: string; lat: number; lng: number }[];
  const rows = async (s: Student) => (await s.client.from('location_shares').select('lat, lng').eq('owner_id', a.id)).data ?? [];

  it('ghost is on by default; only connections can be picked', async () => {
    expect(await a.api.locationSharing()).toEqual({ ghost: true, active: null, approx: null });
    expect(await a.api.startLocationShare({ personIds: [c.id], minutes: 15, position: EXACT })).toEqual({ ok: false, reason: 'nobody' });
    expect(await a.api.startLocationShare({ personIds: [b.id], minutes: 45, position: EXACT })).toEqual({ ok: false, reason: 'bad_duration' });
    await expect(a.api.startLocationShare({ personIds: [b.id], minutes: 15 })).rejects.toThrow('position_required');
  });
  it('stores and returns only an approximate point, to the picked person alone', async () => {
    const r = await a.api.startLocationShare({ personIds: [b.id], minutes: 15, position: EXACT });
    expect(r).toMatchObject({ ok: true, state: { approx: { lat: 13.063017, lng: 77.586516 }, active: { personIds: [b.id], names: ['Bilal'] } } });
    const stored = ok(await admin.from('location_shares').select('lat, lng').eq('owner_id', a.id));
    expect(stored).toEqual([{ lat: 13.063017, lng: 77.586516 }]);
    expect(await sharedWith(b)).toMatchObject([{ ownerId: a.id, lat: 13.063017, lng: 77.586516 }]);
    expect(await rows(b)).toHaveLength(1);
    expect(await sharedWith(c)).toEqual([]);
    expect(await rows(c)).toEqual([]);
    const anon = createClient(URL, ANON, { auth: { persistSession: false } });
    expect((await anon.from('location_shares').select('*')).error).toBeTruthy();
    expect((await anon.rpc('locations_shared_with_me')).error).toBeTruthy();
  });
  it('is unreadable after expiry', async () => {
    ok(await admin.from('location_shares').update({ expires_at: new Date(Date.now() - 1000).toISOString() }).eq('owner_id', a.id));
    expect(await sharedWith(b)).toEqual([]);
    expect(await rows(b)).toEqual([]);
    expect((await a.api.extendLocationShare()).active).toBeNull();
    expect(await a.api.locationSharing()).toMatchObject({ active: null, approx: null });
  });
  it('can be extended up to an hour and stopped', async () => {
    await a.api.startLocationShare({ personIds: [b.id], minutes: 60, position: EXACT });
    expect((await a.api.extendLocationShare()).active!.minutesLeft).toBe(60);
    expect((await a.api.stopLocationShare()).active).toBeNull();
    expect(await sharedWith(b)).toEqual([]);
  });
  it('never reaches a blocked person', async () => {
    await a.api.startLocationShare({ personIds: [b.id], minutes: 15, position: EXACT });
    ok(await admin.from('blocks').insert({ blocker_id: b.id, blocked_id: a.id }));
    expect(await sharedWith(b)).toEqual([]);
    expect(await rows(b)).toEqual([]);
    expect(await a.api.shareTargets()).toEqual([]);
  });
});
