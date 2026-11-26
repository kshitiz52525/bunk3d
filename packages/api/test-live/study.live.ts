import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { createSupabaseStudy } from '../src/supabase/study';
import type { StudyApi } from '../src/contract';

const URL = process.env.SUPABASE_URL!;
const ANON = process.env.SUPABASE_ANON_KEY!;
const SERVICE = process.env.SUPABASE_SERVICE_ROLE_KEY!;
if (!URL || !ANON || !SERVICE) throw new Error('Run through packages/db/live.mjs (needs SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY)');

const stamp = Date.now().toString(36);
const admin = createClient(URL, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });
const created: string[] = [];
let campusId = '';
let subjectId = '';
const noteIds: string[] = [];

type Student = { api: StudyApi; client: SupabaseClient; id: string };
async function newStudent(tag: string): Promise<Student> {
  const email = `live-study-${tag}-${stamp}@bunk3d-test.example`;
  const password = `Pw-${stamp}-${tag}-aA1!`;
  const { data, error } = await admin.auth.admin.createUser({ email, password, email_confirm: true });
  if (error) throw error;
  const id = data.user.id;
  created.push(id);
  const up = await admin.from('users').update({ campus_id: campusId, verified_status: 'verified', onboarding: 'done' }).eq('id', id);
  if (up.error) throw up.error;
  const prof = await admin.from('profiles').insert({ user_id: id, campus_id: campusId, name: `Live ${tag.toUpperCase()}student`, username: `ls${tag}${stamp}`, degree: 'B.Tech', dept: 'CSE', year: '3rd' });
  if (prof.error) throw prof.error;
  const client = createClient(URL, ANON, { auth: { persistSession: false, autoRefreshToken: false } });
  const { error: e2 } = await client.auth.signInWithPassword({ email, password });
  if (e2) throw e2;
  return { api: createSupabaseStudy({ client }), client, id };
}

let a: Student;
let b: Student;

beforeAll(async () => {
  const c = await admin.from('campuses').insert({ slug: `live-study-${stamp}`, short: 'LST', name: `Live Study Test ${stamp}`, city: 'Test', verify_method: 'id', status: 'live', seed: true }).select('id').single();
  if (c.error) throw c.error;
  campusId = c.data.id;
  const s = await admin.from('subjects').insert({ campus_id: campusId, code: 'LV501', name: 'Live Test Subject', short: 'LTS', sem: 5, branch: 'CSE', seed: true }).select('id').single();
  if (s.error) throw s.error;
  subjectId = s.data.id;
  a = await newStudent('a');
  b = await newStudent('b');
});

afterAll(async () => {
  // Storage first (rows do not remove files), then accounts, then the campus (cascades subjects, notes, deadlines).
  if (noteIds.length) {
    const { data } = await admin.from('note_files').select('path').in('note_id', noteIds);
    if (data?.length) await admin.storage.from('notes').remove(data.map((f) => f.path));
  }
  for (const id of created) await admin.auth.admin.deleteUser(id);
  if (campusId) await admin.from('campuses').delete().eq('id', campusId);
  const { count } = await admin.from('users').select('*', { count: 'exact', head: true }).in('id', created);
  expect(count).toBe(0);
});

const pdf = 'data:application/pdf;base64,JVBERi0xLjQKJSVFT0Y=';
const upload = (over = {}) => ({
  title: 'Live test paper', kind: 'pyq' as const, subjectId, sem: 5, examYear: 2024, examLabel: 'End-sem', anon: true, rightsConfirmed: true,
  files: [{ name: 'a.pdf', sizeBytes: 14, mime: 'application/pdf', uri: pdf }], ...over,
});

describe('notes with real storage', () => {
  it('refuses an upload without the rights box', async () => {
    expect(await a.api.upload(upload({ rightsConfirmed: false }))).toEqual({ ok: false, reason: 'rights' });
  });
  it('uploads an anonymous PDF', async () => {
    const r = await a.api.upload(upload());
    expect(r.ok).toBe(true);
    if (r.ok) noteIds.push(r.id);
  });
  it('a classmate reads it through a signed URL and learns nothing about the uploader', async () => {
    const n = (await b.api.getNote(noteIds[0]))!;
    expect(n).toMatchObject({ authorLabel: 'Anonymous', isAnon: true, mine: false });
    expect(n.files).toHaveLength(1);
    expect((await fetch(n.files![0].url)).ok).toBe(true);
    expect(JSON.stringify(n)).not.toContain(a.id);
    const path = (await admin.from('note_files').select('path').eq('note_id', noteIds[0]).single()).data!.path;
    expect(path).not.toContain(a.id);
    const bucket = b.client.storage.from('notes');
    const info = await bucket.info(path);
    expect(JSON.stringify(info)).not.toContain(a.id);
    const list = await bucket.list(path.split('/')[0]);
    expect(JSON.stringify(list)).not.toContain(a.id);
    expect((await b.client.from('notes').select('author_id')).error).toBeTruthy();
  });
  it('cannot upload without a folder from the database', async () => {
    const r = await b.client.storage.from('notes').upload(`${b.id}/x.pdf`, new Blob([new Uint8Array([1])], { type: 'application/pdf' }), { contentType: 'application/pdf' });
    expect(r.error).toBeTruthy();
  });
  it('upvotes and saves', async () => {
    expect(await b.api.toggleUpvote(noteIds[0])).toEqual({ upvoted: true, upvotes: 1 });
    expect((await b.api.toggleSave(noteIds[0])).saved).toBe(true);
    expect((await b.api.savedNotes()).map((n) => n.id)).toEqual(noteIds);
    await expect(a.api.toggleUpvote(noteIds[0])).rejects.toThrow('own_note');
    expect((await a.api.myUploads()).map((n) => n.id)).toEqual(noteIds);
  });
});

describe('home and deadlines', () => {
  it('lists the subject on home', async () => {
    expect((await a.api.subjects()).map((s) => s.id)).toEqual([subjectId]);
    expect((await a.api.home()).trending.map((n) => n.id)).toEqual(noteIds);
  });
  it('adds a deadline and a classmate confirms it', async () => {
    const d = await a.api.addDeadline({ type: 'EXAM', title: 'Live viva', meta: 'Lab 2', dueAt: Date.now() + 3 * 86_400_000 });
    expect(d).toMatchObject({ votes: 1, confirmed: false });
    expect(await b.api.confirmDeadline(d.id)).toMatchObject({ votes: 2, confirmedByMe: true });
  });
  it('attendance is empty without a timetable', async () => {
    expect(await a.api.attendance()).toMatchObject({ today: [], subjects: [] });
    expect(await a.api.myTimetable()).toBeNull();
  });
});
