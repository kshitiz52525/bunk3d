import type { RealtimeChannel, SupabaseClient } from '@supabase/supabase-js';
import type {
  ChannelMessage, ChannelView, ClubApproval, ClubChannel, ClubDetail, ClubEventRow, ClubMember, ClubPost, ClubSummary, CloutBoard,
  CrewApi, MembershipState, PostAsClubResult, QuestBoard, SendChannelResult, TaskDetail, TaskGroup,
} from '../contract';
import { currentUserId, rpc, type AdapterDeps } from './common';

// Avatar colour is presentation only: the same user id always gets the same tint.
const TINTS = ['#D4FF3A', '#B49CFF', '#FF6B9A', '#5CC8FF', '#FFB547', '#3DDC97'];
export const tintFor = (id: string) => TINTS[[...id].reduce((a, c) => a + c.charCodeAt(0), 0) % TINTS.length]!;

/**
 * Change notifications for crew and dm. Realtime carries no content: only the caller's own `live_signals` row and
 * the club channel rows RLS lets them see. Screens reload through the database functions when it fires.
 */
export function liveSource(client: SupabaseClient, name: string) {
  const listeners = new Set<() => void>();
  let channel: RealtimeChannel | null = null;
  let starting = false;
  const emit = () => listeners.forEach((l) => l());

  async function start() {
    if (channel || starting) return;
    starting = true;
    try {
      const uid = await currentUserId(client);
      if (!listeners.size) return;
      channel = client
        .channel(`${name}-${Math.random().toString(36).slice(2)}`)
        .on('postgres_changes', { event: '*', schema: 'public', table: 'live_signals', filter: `user_id=eq.${uid}` }, emit)
        .on('postgres_changes', { event: '*', schema: 'public', table: 'club_channels' }, emit)
        .subscribe();
    } catch {
      // Signed out: nothing to listen to.
    } finally {
      starting = false;
    }
  }

  return {
    /** For the caller's own actions, so screens refresh without waiting for the network. */
    emit,
    subscribe(fn: () => void) {
      const l = () => fn();
      listeners.add(l);
      void start();
      return () => {
        listeners.delete(l);
        if (!listeners.size && channel) {
          void client.removeChannel(channel);
          channel = null;
        }
      };
    },
  };
}

type RawMessage = Omit<ChannelMessage, 'author'> & { author: Omit<ChannelMessage['author'], 'tint'> };
const message = (m: RawMessage): ChannelMessage => ({ ...m, author: { ...m.author, tint: tintFor(m.author.id) } });

/** The Crew on Supabase. Eligibility, visibility and all money come from the database functions. */
/** Paid club tasks do not create a real gig yet, so never hand the screen an id it would link to. */
function noGigLink<T extends { reward?: { kind: string; gigId?: string } }>(task: T): T {
  return task?.reward?.kind === 'paid' ? { ...task, reward: { ...task.reward, gigId: '' } } : task;
}

export function createSupabaseCrew({ client }: AdapterDeps): CrewApi {
  const live = liveSource(client, 'crew');
  const call = <T,>(fn: string, args?: Record<string, unknown>) => rpc<T>(client, fn, args);
  const change = async <T,>(fn: string, args?: Record<string, unknown>) => {
    const r = await call<T>(fn, args);
    live.emit();
    return r;
  };

  return {
    listClubs: (filter) => call<{ mine: ClubSummary[]; discover: ClubSummary[]; openTaskCount: number }>('crew_list_clubs', { p_filter: filter }),
    getClub: (clubId) => call<ClubDetail>('crew_get_club', { p_club: clubId }),
    joinClub: (clubId) => change<MembershipState>('crew_join_club', { p_club: clubId }),
    leaveClub: (clubId) => change<MembershipState>('set_club_membership', { p_club: clubId, p_join: false }),
    listClubPosts: (clubId) => call<ClubPost[]>('crew_list_posts', { p_club: clubId }),
    listClubEvents: (clubId) => call<ClubEventRow[]>('crew_list_events', { p_club: clubId }),
    listClubMembers: (clubId) => call<ClubMember[]>('crew_list_members', { p_club: clubId }),

    listMyTasks: (filter) => call<TaskGroup[]>('crew_list_tasks', { p_filter: filter }),
    getTask: (taskId) => call<TaskDetail>('crew_get_task', { p_task: taskId }).then(noGigLink),
    advanceTask: (taskId, action, proof) =>
      change<TaskDetail>('crew_advance_task', { p_task: taskId, p_action: action, p_attachment: proof?.attachmentName ?? null }).then(noGigLink),
    async askTaskQuestion(taskId, text) {
      await change('crew_ask_task_question', { p_task: taskId, p_text: text });
      return { ok: true };
    },

    listQuests: () => call<QuestBoard>('crew_list_quests'),
    async enrollQuest(questId) { return { enrolled: await change<boolean>('crew_enroll_quest', { p_quest: questId }) }; },
    async submitQuestMilestone(questId) { return { ok: await change<boolean>('crew_submit_quest', { p_quest: questId }) }; },
    cloutBoard: (scope) => call<CloutBoard>('crew_clout_board', { p_scope: scope }),

    listChannels: (clubId) => call<ClubChannel[]>('crew_list_channels', { p_club: clubId }),
    async getChannel(clubId, channelId) {
      const v = await call<Omit<ChannelView, 'messages'> & { messages: RawMessage[] }>('crew_get_channel', { p_club: clubId, p_channel: channelId });
      return { ...v, messages: v.messages.map(message) };
    },
    async sendChannelMessage(clubId, channelId, text): Promise<SendChannelResult> {
      const r = await change<{ ok: true; message: RawMessage } | Extract<SendChannelResult, { ok: false }>>(
        'crew_send_channel_message', { p_club: clubId, p_channel: channelId, p_text: text });
      return r.ok ? { ok: true, message: message(r.message) } : r;
    },
    async setChannelMuted(clubId, muted) { await change('crew_set_channel_muted', { p_club: clubId, p_muted: muted }); },
    subscribe: live.subscribe,

    adminListMembers: (clubId) => call<ClubMember[]>('crew_admin_list_members', { p_club: clubId }),
    async adminSetMemberRole(clubId, userId, role) { await change('crew_admin_set_member_role', { p_club: clubId, p_user: userId, p_role: role }); },
    async adminRemoveMember(clubId, userId) { await change('crew_admin_remove_member', { p_club: clubId, p_user: userId }); },
    adminListApprovals: (clubId) => call<ClubApproval[]>('crew_admin_list_approvals', { p_club: clubId }),
    async adminDecideApproval(clubId, userId, approve) { await change('crew_admin_decide_approval', { p_club: clubId, p_user: userId, p_approve: approve }); },
    adminListTasks: (clubId) => call<TaskDetail[]>('crew_admin_list_tasks', { p_club: clubId }),
    adminCreateTask: (clubId, input) =>
      change<TaskDetail>('crew_admin_create_task', {
        p_club: clubId,
        p_title: input.title,
        p_assignee: input.assigneeId,
        p_due: new Date(input.dueMs).toISOString(),
        p_deliverables: input.deliverables,
        p_reward: input.reward.kind,
        p_xp: input.reward.kind === 'xp' ? input.reward.xp : null,
        p_pay_paise: input.reward.kind === 'paid' ? input.reward.payPaise : null,
      }),
    adminReviewTask: (taskId, decision, note) => change<TaskDetail>('crew_admin_review_task', { p_task: taskId, p_decision: decision, p_note: note ?? null }),
    adminCreateChannel: (clubId, name, adminOnly) => change<ClubChannel>('crew_admin_create_channel', { p_club: clubId, p_name: name, p_admin_only: adminOnly }),
    async adminPinMessage(clubId, channelId, text) { await change('crew_admin_pin_message', { p_club: clubId, p_channel: channelId, p_text: text }); },
    adminPostAsClub: (clubId, input) => change<PostAsClubResult>('crew_admin_post', { p_club: clubId, p_body: input.body, p_event: input.eventId ?? null }),
  };
}
