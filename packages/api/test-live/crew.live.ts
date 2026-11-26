import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { createSupabaseCrew } from '../src/supabase/crew';
import type { CrewApi } from '../src/contract';

const URL = process.env.SUPABASE_URL!;
const ANON = process.env.SUPABASE_ANON_KEY!;
const SERVICE = process.env.SUPABASE_SERVICE_ROLE_KEY!;
if (!URL || !ANON || !SERVICE) throw new Error('Run through packages/db/live.mjs (needs SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY)');

const stamp = Date.now().toString(36);
const admin = createClient(URL, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });
const created: string[] = [];
const clients: SupabaseClient[] = [];
let campusId = '';

const must = <T,>(r: { data: T; error: { message: string } | null }): T => {
  if (r.error) throw new Error(r.error.message);
  return r.data;
};

type Student = { api: CrewApi; client: SupabaseClient; id: string };
async function newStudent(tag: string, name: string): Promise<Student> {
  const email = `live-crew-${tag}-${stamp}@bunk3d-test.example`;
  const password = `Pw-${stamp}-${tag}-aA1!`;
  const { data, error } = await admin.auth.admin.createUser({ email, password, email_confirm: true });
  if (error) throw error;
  const id = data.user.id;
  created.push(id);
  must(await admin.from('users').update({ campus_id: campusId, verified_status: 'verified' }).eq('id', id));
  must(await admin.from('profiles').insert({ user_id: id, campus_id: campusId, name, username: `lc${tag}${stamp}`, degree: 'B.Tech', dept: 'CSE', year: '3rd' }));
  const client = createClient(URL, ANON, { auth: { persistSession: false, autoRefreshToken: false } });
  const { error: e2 } = await client.auth.signInWithPassword({ email, password });
  if (e2) throw e2;
  clients.push(client);
  return { api: createSupabaseCrew({ client }), client, id };
}

let lead: Student;
let member: Student;
let clubId = '';
let approvalClubId = '';

beforeAll(async () => {
  const campus = must(await admin.from('campuses').insert({ slug: `live-crew-${stamp}`, short: 'LCR', name: `Live Crew ${stamp}`, city: 'Test', verify_method: 'id', status: 'live', wave: 3 }).select('id').single());
  campusId = campus!.id;
  const clubs = must(await admin.from('clubs').insert([
    { campus_id: campusId, slug: 'open', short: 'OPN', name: 'Live Open Club', category: 'Tech', join_mode: 'open' },
    { campus_id: campusId, slug: 'appr', short: 'APR', name: 'Live Approval Club', category: 'Tech', join_mode: 'approval' },
  ]).select('id, slug'));
  clubId = clubs!.find((c) => c.slug === 'open')!.id;
  approvalClubId = clubs!.find((c) => c.slug === 'appr')!.id;
  lead = await newStudent('lead', 'Live Lead');
  member = await newStudent('mem', 'Live Member');
  must(await admin.from('club_members').insert([{ club_id: clubId, user_id: lead.id, role: 'lead' }, { club_id: approvalClubId, user_id: lead.id, role: 'lead' }]));
});

afterAll(async () => {
  for (const c of clients) await c.removeAllChannels();
  for (const id of created) await admin.auth.admin.deleteUser(id);
  if (campusId) must(await admin.from('campuses').delete().eq('id', campusId)); // cascades to clubs, channels, tasks, posts
  const { count } = await admin.from('users').select('*', { count: 'exact', head: true }).in('id', created);
  expect(count).toBe(0);
});

describe('clubs and approvals', () => {
  it('joins open clubs at once and approval clubs after a lead says yes', async () => {
    expect(await member.api.joinClub(clubId)).toBe('joined');
    expect(await member.api.joinClub(approvalClubId)).toBe('pending');
    expect((await lead.api.adminListApprovals(approvalClubId)).map((a) => a.userId)).toEqual([member.id]);
    await expect(member.api.adminListApprovals(approvalClubId)).rejects.toThrow('forbidden');
    await lead.api.adminDecideApproval(approvalClubId, member.id, true);
    expect((await member.api.getClub(approvalClubId)).state).toBe('joined');
    expect(await member.api.leaveClub(approvalClubId)).toBe('none');
    const list = await member.api.listClubs('All');
    expect(list.mine.map((c) => c.id)).toEqual([clubId]);
    expect(list.discover.map((c) => c.id)).toEqual([approvalClubId]);
  });
  it('posts as the club with a real name', async () => {
    expect(await member.api.adminPostAsClub(clubId, { body: 'hi' })).toEqual({ ok: false, reason: 'not_admin' });
    const r = await lead.api.adminPostAsClub(clubId, { body: 'Hello from the live test' });
    expect(r.ok && r.post.postedBy.name).toBe('Live Lead');
    expect((await member.api.listClubPosts(clubId))[0]!.postedBy.name).toBe('Live Lead');
  });
  it('does not let a client read or write the tables directly', async () => {
    expect((await member.client.from('club_messages').select('*')).error).toBeTruthy();
    expect((await member.client.from('club_tasks').select('*')).error).toBeTruthy();
    expect((await member.client.from('club_members').update({ role: 'lead' }).eq('user_id', member.id).select()).error).toBeTruthy();
  });
});

describe('club chat with Realtime', () => {
  it('notifies a subscribed member of a new message', async () => {
    let fired = 0;
    const off = member.api.subscribe(() => fired++);
    await new Promise((r) => setTimeout(r, 3000));
    expect((await lead.api.sendChannelMessage(clubId, 'general', 'live hello')).ok).toBe(true);
    await expect.poll(() => fired, { timeout: 15_000 }).toBeGreaterThan(0);
    off();
    const view = await member.api.getChannel(clubId, 'general');
    expect(view.messages.at(-1)).toMatchObject({ text: 'live hello', mine: false });
    expect(view.messages.at(-1)!.author.tint).toMatch(/^#/);
  });
  it('keeps admin-only channels to admins', async () => {
    const ch = await lead.api.adminCreateChannel(clubId, 'Announcements', true);
    expect(await member.api.sendChannelMessage(clubId, ch.id, 'x')).toEqual({ ok: false, reason: 'admin_only' });
  });
});

describe('tasks and clout', () => {
  it('walks a paid task and shows the database take-home', async () => {
    const t = await lead.api.adminCreateTask(clubId, { title: 'Desk', assigneeId: member.id, dueMs: Date.now() + 3 * 86_400_000, deliverables: ['Be there'], reward: { kind: 'paid', payPaise: 100_000 } });
    expect(t.reward.kind === 'paid' && t.reward.takeHome.takeHomePaise).toBe(100_000); // first Rs 1,000 is fee free
    await expect(member.api.advanceTask(t.id, 'submit')).rejects.toThrow('That step is not available for this task.');
    await member.api.advanceTask(t.id, 'accept');
    await member.api.advanceTask(t.id, 'start');
    expect((await member.api.advanceTask(t.id, 'submit', { attachmentName: 'a.jpg' })).status).toBe('review');
    expect((await lead.api.adminReviewTask(t.id, 'approve')).status).toBe('approved');
    expect((await member.api.listMyTasks('Done'))[0]!.items.map((x) => x.id)).toContain(t.id);
  });
  it('ranks clubs only, with XP from approved tasks', async () => {
    const t = await lead.api.adminCreateTask(clubId, { title: 'Slides', assigneeId: member.id, dueMs: Date.now() + 86_400_000, deliverables: [], reward: { kind: 'xp', xp: 40 } });
    await member.api.advanceTask(t.id, 'accept');
    await member.api.advanceTask(t.id, 'start');
    await member.api.advanceTask(t.id, 'submit');
    await lead.api.adminReviewTask(t.id, 'approve');
    const board = await member.api.cloutBoard('campus');
    expect(board.rows[0]).toMatchObject({ rank: 1, clubId, xp: 40, mine: true });
  });
});
