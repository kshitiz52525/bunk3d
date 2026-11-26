import { CHAT_FILTERS, chatMatchesFilter } from '@bunk3d/core';
import type { ChatList, ChatRow, ChatView, DmApi, MessageRequest, PersonHit, RequestQuotaView, SendResult, SquadView } from '../contract';
import { rpc, type AdapterDeps } from './common';
import { liveSource, tintFor } from './crew';

type RawRow = Omit<ChatRow, 'tint'> & { tint?: string; userId?: string };
type RawSquad = Omit<SquadView, 'members' | 'messages'> & {
  members: Omit<SquadView['members'][number], 'tint'>[];
  messages: (Omit<SquadView['messages'][number], 'tint'> & { userId?: string })[];
};
/** The lime tile used for yourself and for squads. */
const LIME = '#D4FF3A';

/** DMs and squads on Supabase. Who may read or send, the request limit and receipts are all decided by the database. */
export function createSupabaseDm({ client }: AdapterDeps): DmApi {
  const live = liveSource(client, 'dm');
  const call = <T,>(fn: string, args?: Record<string, unknown>) => rpc<T>(client, fn, args);
  const change = async <T,>(fn: string, args?: Record<string, unknown>) => {
    const r = await call<T>(fn, args);
    live.emit();
    return r;
  };

  return {
    async listChats(filter): Promise<ChatList> {
      const r = await call<{ locked: boolean; rows: RawRow[]; requestCount: number }>('dm_list_chats');
      const all: ChatRow[] = r.rows.map(({ userId, tint, ...row }) => ({ ...row, tint: tint ?? tintFor(userId ?? row.id) }));
      return {
        locked: r.locked,
        rows: all.filter((x) => chatMatchesFilter(x, filter)),
        counts: Object.fromEntries(CHAT_FILTERS.map((f) => [f, all.filter((x) => chatMatchesFilter(x, f)).length])) as ChatList['counts'],
        requestCount: r.requestCount,
      };
    },
    async listRequests() {
      const rows = await call<Omit<MessageRequest, 'tint'>[]>('dm_list_requests');
      return rows.map((r) => ({ ...r, tint: tintFor(r.userId) }));
    },
    acceptRequest: (requestId) => change<string>('dm_accept_request', { p_request: requestId }),
    async ignoreRequest(requestId) { await change('dm_ignore_request', { p_request: requestId }); },
    unreadCount: () => call<number>('dm_unread_count'),
    requestQuota: () => call<RequestQuotaView>('dm_request_quota'),

    async getChat(chatId) {
      const v = await call<Omit<ChatView, 'person'> & { person: Omit<ChatView['person'], 'tint'> }>('dm_get_chat', { p_chat: chatId });
      return { ...v, person: { ...v.person, tint: tintFor(v.person.userId) } };
    },
    async openChatWith(userId) { return { chatId: await call<string>('dm_open_chat', { p_user: userId }) }; },
    sendMessage: (chatId, text) => change<SendResult>('dm_send_message', { p_chat: chatId, p_text: text }),
    async searchPeople(query): Promise<PersonHit[]> {
      const rows = await call<{ user_id: string; name: string; initials: string; shares_club: boolean }[]>('dm_search_people', { p_query: query });
      // The function returns verified students only.
      return rows.map((p) => ({ userId: p.user_id, name: p.name, initials: p.initials, tint: tintFor(p.user_id), verified: true, sharesClub: p.shares_club }));
    },
    sharePhoto: (userId, ref) =>
      change<SendResult>('dm_send_photo', { p_recipient: userId, p_post: ref.postId ?? null, p_media: ref.mediaId ?? null, p_name: ref.name ?? 'Photo' }),
    async setReadReceipts(on) { await change('dm_set_read_receipts', { p_on: on }); },
    getReadReceipts: () => call<boolean>('dm_get_read_receipts'),
    async setChatMuted(chatId, muted) { await change('dm_set_chat_muted', { p_chat: chatId, p_muted: muted }); },
    async blockPerson(chatId) { await change('dm_block', { p_chat: chatId }); },

    async getSquad(squadId) {
      const s = await call<RawSquad>('dm_get_squad', { p_squad: squadId });
      return {
        ...s,
        members: s.members.map((m) => ({ ...m, tint: m.me ? LIME : tintFor(m.userId) })),
        messages: s.messages.map(({ userId, ...m }) => ({ ...m, tint: userId ? tintFor(userId) : '' })),
      };
    },
    async sendSquadMessage(squadId, text) { await change('dm_send_squad_message', { p_squad: squadId, p_text: text }); },
    async voteSquadPoll(squadId, pollId, optionId) { await change('dm_vote_squad_poll', { p_squad: squadId, p_poll: pollId, p_option: optionId }); },
    async setSquadMuted(squadId, muted) { await change('dm_set_squad_muted', { p_squad: squadId, p_muted: muted }); },
    async squadInvite(squadId) {
      const token = await call<string>('squad_invite', { p_squad: squadId });
      return { url: `bunk3d://squad/${squadId}?invite=${token}`, expiresInHours: 24 };
    },
    async leaveSquad(squadId) { await change('dm_leave_squad', { p_squad: squadId }); },

    subscribe: live.subscribe,
  };
}
