import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { createSupabaseDm } from '../src/supabase/dm';
import type { DmApi } from '../src/contract';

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

type Student = { api: DmApi; client: SupabaseClient; id: string };
async function newStudent(tag: string, name: string): Promise<Student> {
  const email = `live-dm-${tag}-${stamp}@bunk3d-test.example`;
  const password = `Pw-${stamp}-${tag}-aA1!`;
  const { data, error } = await admin.auth.admin.createUser({ email, password, email_confirm: true });
  if (error) throw error;
  const id = data.user.id;
  created.push(id);
  must(await admin.from('users').update({ campus_id: campusId, verified_status: 'verified' }).eq('id', id));
  must(await admin.from('profiles').insert({ user_id: id, campus_id: campusId, name, username: `ld${tag}${stamp}`, degree: 'B.Tech', dept: 'CSE', year: '3rd' }));
  const client = createClient(URL, ANON, { auth: { persistSession: false, autoRefreshToken: false } });
  const { error: e2 } = await client.auth.signInWithPassword({ email, password });
  if (e2) throw e2;
  clients.push(client);
  return { api: createSupabaseDm({ client }), client, id };
}

let a: Student;
let b: Student;
let c: Student;

beforeAll(async () => {
  const campus = must(await admin.from('campuses').insert({ slug: `live-dm-${stamp}`, short: 'LDM', name: `Live DM ${stamp}`, city: 'Test', verify_method: 'id', status: 'live' }).select('id').single());
  campusId = campus!.id;
  a = await newStudent('a', 'Asha Live');
  b = await newStudent('b', 'Bala Live');
  c = await newStudent('c', 'Chitra Live');
});

afterAll(async () => {
  for (const cl of clients) await cl.removeAllChannels();
  for (const id of created) await admin.auth.admin.deleteUser(id); // cascades to chats, messages, squad membership
  if (campusId) must(await admin.from('campuses').delete().eq('id', campusId)); // cascades to squads
  const { count } = await admin.from('users').select('*', { count: 'exact', head: true }).in('id', created);
  expect(count).toBe(0);
});

describe('message requests, receipts and Realtime', () => {
  let chatId = '';
  it('a first message to a stranger is a request, delivered live', async () => {
    expect((await a.api.searchPeople('bala')).map((p) => [p.userId, p.sharesClub])).toEqual([[b.id, false]]);
    let fired = 0;
    const off = b.api.subscribe(() => fired++);
    await new Promise((r) => setTimeout(r, 3000));
    chatId = (await a.api.openChatWith(b.id)).chatId;
    expect(await a.api.sendMessage(chatId, 'hello')).toMatchObject({ ok: true, asRequest: true });
    await expect.poll(() => fired, { timeout: 15_000 }).toBeGreaterThan(0);
    off();
    expect(await a.api.sendMessage(chatId, 'again')).toMatchObject({ ok: false, reason: 'request_pending' });
    expect((await a.api.requestQuota()).remaining).toBe(19);
    expect(await b.api.unreadCount()).toBe(1);
  });
  it('accepting opens the chat; read receipts are mutual', async () => {
    const [req] = await b.api.listRequests();
    expect(await b.api.acceptRequest(req!.id)).toBe(chatId);
    await b.api.getChat(chatId);
    expect((await a.api.getChat(chatId)).messages[0]!.readAtMs).toBeTruthy();
    await a.api.setReadReceipts(false);
    const off = await a.api.getChat(chatId);
    expect(off.receiptsVisible).toBe(false);
    expect(off.messages.some((m) => m.readAtMs)).toBe(false);
    const list = await b.api.listChats('People');
    expect(list.rows[0]).toMatchObject({ id: chatId, name: 'Asha Live', unread: 0 });
  });
  it('outsiders cannot read, and nobody can select the tables', async () => {
    await expect(c.api.getChat(chatId)).rejects.toThrow('Chat not found');
    expect((await a.client.from('dm_messages').select('*')).error).toBeTruthy();
    expect((await c.client.from('dm_chats').select('*')).error).toBeTruthy();
  });
  it('shares a photo and blocking ends the chat both ways', async () => {
    const r = await a.api.sharePhoto(b.id, { name: 'sketch.jpg' });
    expect(r.ok && r.message.photo?.name).toBe('sketch.jpg');
    await b.api.blockPerson(chatId);
    expect(await a.api.sendMessage(chatId, 'x')).toMatchObject({ ok: false, reason: 'cannot_send' });
    expect(await b.api.sendMessage(chatId, 'x')).toMatchObject({ ok: false, reason: 'cannot_send' });
  });
});

describe('squads', () => {
  it('invites, joins, polls and leaves', async () => {
    const squadId = must(await a.client.rpc('create_squad', { p_name: 'Live squad' })) as string;
    const inv = await a.api.squadInvite(squadId);
    const token = inv.url.split('invite=')[1]!;
    expect(must(await c.client.rpc('join_squad', { p_token: token }))).toBe(squadId);
    must(await a.client.rpc('create_squad_poll', { p_squad: squadId, p_question: 'When?', p_options: ['Thu', 'Fri'] }));
    await c.api.sendSquadMessage(squadId, 'in');
    let s = await c.api.getSquad(squadId);
    await c.api.voteSquadPoll(squadId, s.poll!.id, s.poll!.options[1]!.id);
    s = await c.api.getSquad(squadId);
    expect(s.poll!.options.map((o) => o.votes)).toEqual([0, 1]);
    expect(s.members).toHaveLength(2);
    expect((await a.api.listChats('Squads')).rows[0]).toMatchObject({ name: 'Live squad', tag: 'SQUAD · 2' });
    await c.api.leaveSquad(squadId);
    await expect(c.api.getSquad(squadId)).rejects.toThrow('Squad not found');
  });
});
