import type { BlockedUser, ModCase, ModQueue, ModStatus, ModVoteResult, MyStanding, ReportResult, SafetyApi } from '../contract';
import { rpc, type AdapterDeps } from './common';

/** Reports, blocks, standing and the Campus Mod queue on Supabase. Who is a Mod, and every outcome, is decided by the database. */
export function createSupabaseSafety({ client }: AdapterDeps): SafetyApi {
  return {
    async report(input) {
      return rpc<ReportResult>(client, 'safety_report', {
        p_kind: input.targetKind, p_id: input.targetId, p_reason: input.reason, p_note: input.note ?? null, p_also_block: !!input.alsoBlock,
      });
    },
    async blockUser(userId) {
      await rpc(client, 'safety_block_user', { p_user: userId });
    },
    async unblockUser(userId) {
      await rpc(client, 'safety_unblock_user', { p_id: userId });
    },
    async blockedUsers() {
      return rpc<BlockedUser[]>(client, 'safety_blocked_users');
    },
    async myStanding() {
      return rpc<MyStanding>(client, 'safety_my_standing');
    },
    async isHiddenPendingReview(targetKind, targetId) {
      return rpc<boolean>(client, 'safety_is_hidden', { p_kind: targetKind, p_id: targetId });
    },
    async modStatus() {
      return rpc<ModStatus>(client, 'safety_mod_status');
    },
    async modQueue() {
      return rpc<ModQueue>(client, 'safety_mod_queue');
    },
    async modCase(id) {
      if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)) throw new Error('Not found');
      return rpc<ModCase>(client, 'safety_mod_case', { p_case: id });
    },
    async modVote(id, vote) {
      return rpc<ModVoteResult>(client, 'safety_mod_vote', { p_case: id, p_vote: vote });
    },
  };
}
