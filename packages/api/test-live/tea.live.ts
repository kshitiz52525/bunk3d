// Tea and Safety adapters against staging. Run after the tea and safety migrations are applied.
// Creates its own campus, community and users, and removes everything (rows and files). Audit log rows stay: it is append only.
// sendPhoto and listSendTargets call DM functions and are covered by the DM live test.
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { createSupabaseTea } from '../src/supabase/tea';
import { createSupabaseSafety } from '../src/supabase/safety';
import type { SafetyApi, TeaApi, TeaScope } from '../src/contract';

const URL = process.env.SUPABASE_URL!;
const ANON = process.env.SUPABASE_ANON_KEY!;
const SERVICE = process.env.SUPABASE_SERVICE_ROLE_KEY!;
if (!URL || !ANON || !SERVICE) throw new Error('Run through packages/db/live.mjs (needs SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY)');

const stamp = Date.now().toString(36);
const admin = createClient(URL, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });
const created: string[] = [];
let campusId = '';
let communityId = '';
const png = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

type Student = { id: string; client: SupabaseClient; tea: TeaApi; safety: SafetyApi };

async function newStudent(tag: string, o: { mod?: boolean; established?: boolean } = {}): Promise<Student> {
  const email = `a1-live-${tag}-${stamp}@bunk3d-test.example`;
  const password = `Pw-${stamp}-${tag}-aA1!`;
  const { data, error } = await admin.auth.admin.createUser({ email, password, email_confirm: true });
  if (error) throw error;
  const id = data.user.id;
  created.push(id);
  const old = new Date(Date.now() - 30 * 86_400_000).toISOString();
  const u = await admin.from('users').update({ campus_id: campusId, verified_status: 'verified', ...(o.established ? { karma: 48, created_at: old } : {}) }).eq('id', id);
  if (u.error) throw u.error;
  const p = await admin.from('profiles').insert({ user_id: id, campus_id: campusId, name: `Live ${tag}`, username: `a1${tag}${stamp}`.slice(0, 30), degree: 'B.Tech', dept: 'CSE', year: '3rd yr' });
  if (p.error) throw p.error;
  if (o.mod) {
    const m = await admin.from('campus_mods').insert({ user_id: id, campus_id: campusId });
    if (m.error) throw m.error;
  }
  const client = createClient(URL, ANON, { auth: { persistSession: false, autoRefreshToken: false } });
  const s = await client.auth.signInWithPassword({ email, password });
  if (s.error) throw s.error;
  return { id, client, tea: createSupabaseTea({ client }), safety: createSupabaseSafety({ client }) };
}

let author: Student, reader: Student, third: Student, mod1: Student, mod2: Student;
let campus: TeaScope;

beforeAll(async () => {
  const c = await admin.from('campuses').insert({ slug: `a1-live-${stamp}`, short: 'A1L', name: `A1 Live College ${stamp}`, city: 'Bengaluru', verify_method: 'id', status: 'live' }).select('id').single();
  if (c.error) throw c.error;
  campusId = c.data.id;
  const com = await admin.from('communities').insert({ slug: `a1-live-${stamp}`, name: `A1 Live ${stamp}`, tags: ['Rant'] }).select('id').single();
  if (com.error) throw com.error;
  communityId = com.data.id;
  campus = { type: 'campus', campusId };
  author = await newStudent('author', { established: true });
  reader = await newStudent('reader');
  third = await newStudent('third');
  mod1 = await newStudent('mod1', { mod: true });
  mod2 = await newStudent('mod2', { mod: true });
}, 120_000);

afterAll(async () => {
  // File names first: the upload rows go with the users.
  const files = await admin.from('tea_uploads').select('path').in('user_id', created);
  const paths = (files.data ?? []).map((f) => f.path as string);
  if (paths.length) await admin.storage.from('tea-media').remove(paths);
  for (const id of created) await admin.auth.admin.deleteUser(id); // cascades to posts, reports, strikes, blocks, cases
  if (communityId) await admin.from('communities').delete().eq('id', communityId);
  if (campusId) await admin.from('campuses').delete().eq('id', campusId);
  const { count } = await admin.from('users').select('*', { count: 'exact', head: true }).in('id', created);
  expect(count).toBe(0);
}, 120_000);

describe('tea', () => {
  let anonId = '';
  let photoId = '';

  it('posts anonymously with a photo and never exposes the author', async () => {
    const r = await author.tea.createPost({ scope: campus, topic: 'Random', body: 'live anon photo', anon: true, media: [{ kind: 'image', uri: png, ratio: 1, alt: 'IMG_1.png' }] });
    if (!r.ok || !r.post) throw new Error(JSON.stringify(r));
    anonId = r.post.id;
    const seen = await reader.tea.getPost(anonId);
    expect(seen?.post.author).toEqual({ anon: true, label: 'Anonymous' });
    expect(JSON.stringify(seen)).not.toContain(author.id);
    expect(seen?.post.media[0]).toMatchObject({ blurred: true, alt: 'Photo' });
    expect((await fetch(seen!.post.media[0]!.uri!)).status).toBe(200);
  });

  it('keeps tables closed to clients', async () => {
    for (const table of ['posts', 'comments', 'post_media', 'tea_uploads', 'mod_cases', 'anon_blocks']) {
      expect((await reader.client.from(table).select('*')).error).toBeTruthy();
    }
    expect((await reader.client.storage.from('tea-media').upload(`a1-evil-${stamp}.png`, new Blob([new Uint8Array([1])], { type: 'image/png' }))).error).toBeTruthy();
  });

  it('a named photo goes to feed and story; others can only view it', async () => {
    const r = await author.tea.createPost({ scope: campus, topic: 'Events', body: 'live named photo', anon: false, alsoStory: true, media: [{ kind: 'image', uri: png, ratio: 1, alt: 'a' }] });
    if (!r.ok || !r.post) throw new Error(JSON.stringify(r));
    photoId = r.post.id;
    const group = (await reader.tea.getStories()).find((g) => g.userId === author.id);
    expect(group?.items[0]?.media.uri).toBeTruthy();
    await reader.tea.markStorySeen(group!.id);
    expect((await reader.tea.getStories()).find((g) => g.userId === author.id)?.seen).toBe(true);
    expect(await reader.tea.addPostToStory(photoId)).toEqual({ ok: false, reason: 'not_yours' });
  });

  it('feed, votes, comments and saves', async () => {
    const feed = await reader.tea.getFeed({ scope: campus, sort: 'new' });
    expect(feed.posts.map((p) => p.id)).toEqual([photoId, anonId]);
    expect(await reader.tea.countNewSince({ scope: campus }, 0)).toBe(2);
    expect(await reader.tea.vote(photoId, 1)).toEqual({ ok: true, score: 1, myVote: 1 });
    const c = await reader.tea.addComment(photoId, { body: 'nice', anon: false });
    expect(c.ok).toBe(true);
    if (c.ok) expect(await third.tea.voteComment(c.comment.id, 1)).toMatchObject({ ok: true, score: 1 });
    expect(await reader.tea.toggleSave(photoId)).toBe(true);
    expect((await author.tea.myStatus()).karma).toBe(49);
  });

  it('polls', async () => {
    const r = await author.tea.createPost({ scope: campus, topic: 'Canteen', body: 'live poll', anon: false, poll: { options: ['a', 'b'], endsInHours: 2 } });
    if (!r.ok || !r.post?.poll) throw new Error(JSON.stringify(r));
    const v = await reader.tea.votePoll(r.post.id, r.post.poll.options[0]!.id);
    expect(v.ok && v.poll.total).toBe(1);
  });

  it('refuses before uploading', async () => {
    expect(await reader.tea.createPost({ scope: campus, topic: 'Random', body: 'x', anon: true })).toEqual({ ok: false, reason: 'anon_locked' });
    const video = { kind: 'video' as const, uri: png, ratio: 0.5625, alt: 'v', durationSec: 16, sizeBytes: 10 };
    expect(await author.tea.createPost({ scope: campus, topic: 'Random', body: '', anon: false, media: [video], storyOnly: true })).toEqual({ ok: false, reason: 'video_too_long' });
  });

  it('communities are separate from campus', async () => {
    expect(await reader.tea.setCommunityMembership(communityId, true)).toMatchObject({ joined: true, members: 1 });
    const r = await reader.tea.createPost({ scope: { type: 'community', communityId }, topic: 'Rant', body: 'live community', anon: false });
    expect(r.ok && r.post?.collegeName).toBe(`A1 Live College ${stamp}`);
    const feed = await reader.tea.getFeed({ scope: { type: 'community', communityId }, sort: 'hot' });
    expect(feed.posts).toHaveLength(1);
    expect((await reader.tea.getFeed({ scope: campus, sort: 'new' })).posts.some((p) => p.body === 'live community')).toBe(false);
    expect((await reader.tea.listCommunities()).joined.map((c) => c.id)).toContain(communityId);
  });
});

describe('safety', () => {
  it('held post goes to Mods, who never see the author; two keeps publish it', async () => {
    const r = await author.tea.createPost({ scope: campus, topic: 'Rant', body: 'ask @someone_live', anon: true });
    expect(r.ok && r.status).toBe('with_mods');
    expect(await mod1.safety.modStatus()).toMatchObject({ isMod: true });
    const q = await mod1.safety.modQueue();
    expect(JSON.stringify(q)).not.toContain(author.id);
    const item = q.items.find((i) => i.source === 'ai')!;
    expect(await mod1.safety.modVote(item.id, 'keep')).toMatchObject({ outcome: 'pending' });
    expect(await mod2.safety.modVote(item.id, 'keep')).toMatchObject({ outcome: 'kept' });
    await expect(reader.safety.modQueue()).rejects.toThrow('Campus Mods only');
  });

  it('three reports hide a post; two removals strike the author, who can appeal once', async () => {
    const p = await author.tea.createPost({ scope: campus, topic: 'Random', body: 'live reported', anon: false });
    if (!p.ok || !p.post) throw new Error(JSON.stringify(p));
    const id = p.post.id;
    await reader.safety.report({ targetKind: 'post', targetId: id, reason: 'spam' });
    await third.safety.report({ targetKind: 'post', targetId: id, reason: 'spam' });
    expect(await mod1.safety.report({ targetKind: 'post', targetId: id, reason: 'spam' })).toMatchObject({ ok: true, hiddenPendingReview: true });
    expect(await reader.safety.isHiddenPendingReview('post', id)).toBe(true);
    expect(await reader.tea.getPost(id)).toBeNull();
    const item = (await mod1.safety.modQueue()).items.find((i) => i.excerpt === 'live reported')!;
    expect(await mod1.safety.modCase(item.id)).toMatchObject({ reportCount: 3 });
    await mod1.safety.modVote(item.id, 'remove');
    expect(await mod2.safety.modVote(item.id, 'remove')).toMatchObject({ outcome: 'removed' });
    expect(await author.safety.myStanding()).toMatchObject({ activeStrikes: 1, action: 'warning', canPost: true });
    const notice = (await author.tea.myModeration()).find((n) => n.kind === 'removed')!;
    await author.tea.appealRemoval(notice.id);
    expect((await author.tea.myModeration()).find((n) => n.id === notice.id)).toMatchObject({ appeal: 'pending' });
  });

  it('blocks, and blocking an anonymous author names nobody', async () => {
    await third.safety.blockUser(author.id);
    expect((await third.safety.blockedUsers())[0]).toMatchObject({ id: author.id, name: 'Live author' });
    await third.safety.unblockUser(author.id);
    const anon = (await third.tea.getFeed({ scope: campus, sort: 'new' })).posts.find((p) => p.author.anon)!;
    await third.safety.report({ targetKind: 'post', targetId: anon.id, reason: 'harassment', alsoBlock: true });
    const list = await third.safety.blockedUsers();
    expect(list[0]?.name).toBe('Author of a reported post');
    expect(JSON.stringify(list)).not.toContain(author.id);
    expect((await third.client.from('blocks').select('*')).data).toEqual([]);
  });
});
