import type {
  Comment, CommentResult, Community, CreatePostResult, Media, ModerationNotice, MyTeaStatus, NewPostInput, OfficialNotice, Poll, Post,
  SendTarget, StoryGroup, TeaApi,
} from '../contract';
import { fail, rpc, type AdapterDeps } from './common';

const BUCKET = 'tea-media';
const URL_SECONDS = 3600;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
/** Ids from seed screens or old links are not database ids; treat them as "not found" instead of erroring. */
const isId = (s: string) => UUID.test(s);

/** Media as the database returns it: a storage path instead of a URL. */
type DbMedia = Media & { path?: string };

const TYPE_BY_EXT: Record<string, string> = {
  jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp', heic: 'image/heic', mp4: 'video/mp4', mov: 'video/quicktime', webm: 'video/webm',
};

/** Tea on Supabase. Visibility, gates, limits and the safety check are all decided by the database. */
export function createSupabaseTea({ client }: AdapterDeps): TeaApi {
  /** Replace storage paths with short-lived signed URLs, in place. Seed media have no path. */
  async function sign(media: DbMedia[]): Promise<void> {
    const paths = [...new Set(media.flatMap((m) => (m.path ? [m.path] : [])))];
    if (!paths.length) return;
    const { data, error } = await client.storage.from(BUCKET).createSignedUrls(paths, URL_SECONDS);
    if (error) fail('createSignedUrls', error);
    const urls = new Map((data ?? []).map((d) => [d.path, d.signedUrl]));
    for (const m of media) {
      if (!m.path) continue;
      m.uri = urls.get(m.path) || undefined;
      delete m.path;
    }
  }
  const signPosts = (posts: Post[]) => sign(posts.flatMap((p) => p.media as DbMedia[]));

  async function upload(m: Media): Promise<{ path: string; size: number }> {
    if (!m.uri) throw new Error('invalid_media');
    const blob = await (await fetch(m.uri)).blob();
    const ext = m.uri.split(/[?#]/)[0]!.split('.').pop()?.toLowerCase() ?? '';
    const type = blob.type.startsWith(`${m.kind}/`) ? blob.type : TYPE_BY_EXT[ext]?.startsWith(`${m.kind}/`) ? TYPE_BY_EXT[ext]! : m.kind === 'video' ? 'video/mp4' : 'image/jpeg';
    const path = await rpc<string>(client, 'tea_new_upload', { p_content_type: type });
    const up = await client.storage.from(BUCKET).upload(path, blob, { contentType: type, upsert: false });
    if (up.error) fail('upload', up.error);
    return { path, size: blob.size };
  }

  const createPostRpc = (input: object, checkOnly: boolean) =>
    rpc<CreatePostResult | { ok: true }>(client, 'tea_create_post', { p_input: input, p_check_only: checkOnly });

  return {
    async getFeed(q) {
      const scopeId = q.scope.type === 'campus' ? q.scope.campusId : q.scope.communityId;
      if (!isId(scopeId)) return { posts: [], official: null, fetchedAt: Date.now() };
      const r = await rpc<{ posts: Post[]; official: OfficialNotice | null; fetchedAt: number }>(client, 'tea_feed', {
        p_scope: q.scope.type, p_scope_id: scopeId, p_sort: q.sort, p_topic: q.topic ?? null,
      });
      await signPosts(r.posts);
      return r;
    },
    async countNewSince(q, since) {
      const scopeId = q.scope.type === 'campus' ? q.scope.campusId : q.scope.communityId;
      if (!isId(scopeId)) return 0;
      return rpc<number>(client, 'tea_count_new', { p_scope: q.scope.type, p_scope_id: scopeId, p_topic: q.topic ?? null, p_since_ms: Math.floor(since) });
    },

    async getStories() {
      const groups = await rpc<StoryGroup[]>(client, 'tea_stories');
      await sign(groups.flatMap((g) => g.items.map((i) => i.media as DbMedia)));
      return groups;
    },
    async markStorySeen(groupId) {
      if (isId(groupId)) await rpc(client, 'tea_mark_story_seen', { p_author: groupId });
    },
    async replyToStory(itemId, text) {
      return rpc(client, 'tea_reply_story', { p_story: itemId, p_text: text });
    },
    async voteStoryPoll(itemId, optionId) {
      if (!isId(itemId) || !isId(optionId)) return { ok: false };
      return rpc(client, 'tea_vote_story_poll', { p_story: itemId, p_option: optionId });
    },

    async getPost(id) {
      if (!isId(id)) return null;
      const r = await rpc<{ post: Post; comments: Comment[] } | null>(client, 'tea_post', { p_post: id });
      if (r) await signPosts([r.post]);
      return r;
    },
    async vote(postId, value) {
      return rpc(client, 'tea_vote', { p_post: postId, p_value: value });
    },
    async votePoll(postId, optionId) {
      if (!isId(postId) || !isId(optionId)) return { ok: false, reason: 'ended' };
      return rpc<{ ok: true; poll: Poll } | { ok: false; reason: 'not_verified' | 'ended' }>(client, 'tea_vote_poll', { p_post: postId, p_option: optionId });
    },
    async voteComment(commentId, value) {
      return rpc(client, 'tea_vote_comment', { p_comment: commentId, p_value: value });
    },
    async addComment(postId, input) {
      return rpc<CommentResult>(client, 'tea_add_comment', { p_post: postId, p_body: input.body, p_anon: input.anon, p_parent: input.parentId ?? null });
    },
    async toggleSave(postId) {
      return rpc<boolean>(client, 'tea_toggle_save', { p_post: postId });
    },

    async createPost(input: NewPostInput): Promise<CreatePostResult> {
      const media = input.media ?? [];
      const payload = {
        ...input,
        media: media.map((m) => ({ kind: m.kind, ratio: m.ratio, alt: m.alt, filter: m.filter, blurred: m.blurred, durationSec: m.durationSec, sizeBytes: m.sizeBytes })),
      };
      // Ask first, so a refusal costs no upload.
      const check = await createPostRpc(payload, true);
      if (!check.ok) return check;

      const uploaded: string[] = [];
      const discard = async () => {
        // Storage only lets an upload that no post uses be removed.
        if (uploaded.length) await client.storage.from(BUCKET).remove(uploaded).catch(() => undefined);
      };
      let result: CreatePostResult;
      try {
        const withPaths = [];
        for (const [i, m] of media.entries()) {
          let file: { path: string; size: number };
          try {
            file = await upload(m);
          } catch (e) {
            if (m.kind === 'video' && /maximum allowed size|too large|413/i.test((e as Error).message)) {
              await discard();
              return { ok: false, reason: 'video_too_big' };
            }
            throw e;
          }
          uploaded.push(file.path);
          withPaths.push({ ...payload.media[i]!, path: file.path, sizeBytes: file.size });
        }
        result = (await createPostRpc({ ...payload, media: withPaths }, false)) as CreatePostResult;
      } catch (e) {
        await discard();
        throw e;
      }
      if (!result.ok) {
        if (result.reason !== 'removed') await discard();
        return result;
      }
      if (result.post) await signPosts([result.post]);
      return result;
    },
    async appealRemoval(noticeId) {
      if (isId(noticeId)) await rpc(client, 'tea_appeal', { p_notice: noticeId });
    },
    async editHeldPost(postId, body) {
      return { ok: await rpc<boolean>(client, 'tea_edit_held_post', { p_post: postId, p_body: body }) };
    },
    async addPostToStory(postId) {
      return rpc(client, 'tea_add_to_story', { p_post: postId });
    },
    async sendPhoto(postId, mediaIndex, targetId) {
      const media = await rpc<string | null>(client, 'tea_media_id', { p_post: postId, p_index: mediaIndex });
      if (!media) throw new Error('not_found');
      // Owned by the DM domain.
      const r = await rpc<{ ok?: boolean; reason?: string } | null>(client, 'dm_share_photo', { p_recipient: targetId, p_post: postId, p_media: media });
      if (r?.ok === false) throw new Error(r.reason ?? 'send_failed');
      return { ok: true };
    },
    async listSendTargets(): Promise<SendTarget[]> {
      // Owned by the DM domain.
      const rows = await rpc<{ user_id: string; name: string; initials: string; shares_club: boolean }[]>(client, 'dm_search_people', { p_query: '' });
      return (rows ?? []).map((r) => ({ id: r.user_id, name: r.name, meta: 'DM', initials: r.initials, tint: '#B49CFF' }));
    },

    async myStatus() {
      return rpc<MyTeaStatus>(client, 'tea_my_status');
    },
    async myModeration() {
      return rpc<ModerationNotice[]>(client, 'tea_my_moderation');
    },
    async dismissNotice(noticeId) {
      // The 'muted' notice is not dismissible; it goes away when the mute ends.
      if (isId(noticeId)) await rpc(client, 'tea_dismiss_notice', { p_notice: noticeId });
    },

    async listCommunities() {
      const all = await rpc<Community[]>(client, 'tea_communities');
      return { joined: all.filter((c) => c.joined), discover: all.filter((c) => !c.joined) };
    },
    async getCommunity(id) {
      return isId(id) ? rpc<Community | null>(client, 'tea_community', { p_community: id }) : null;
    },
    async setCommunityMembership(id, joined) {
      return isId(id) ? rpc<Community | null>(client, 'tea_set_membership', { p_community: id, p_join: joined }) : null;
    },
  };
}
