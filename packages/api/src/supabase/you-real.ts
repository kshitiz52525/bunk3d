import type { SupabaseClient } from '@supabase/supabase-js';
import type { YouApi } from '../contract';
import { currentUserId, fail } from './common';

/**
 * Stop-gap until `you` has its own adapter: a signed-in student must never see invented numbers or someone else's
 * sample content. Own profile figures come from the database; lists with no real source yet are empty.
 * Notices, search, settings and other people's profiles are still sample data.
 */
export function createRealYou(mock: YouApi, client: SupabaseClient): YouApi {
  return {
    ...mock,
    async myProfile() {
      const base = await mock.myProfile();
      const uid = await currentUserId(client);
      const [user, clubs, mod] = await Promise.all([
        client.from('users').select('karma, verified_status').eq('id', uid).single(),
        client.from('club_members').select('role, clubs(id, name)').eq('user_id', uid).eq('state', 'joined'),
        client.from('campus_mods').select('user_id').eq('user_id', uid),
      ]);
      if (user.error) fail('myProfile', user.error);
      type Row = { role: string; clubs: { id: string; name: string } };
      return {
        ...base,
        karma: user.data!.karma,
        verified: user.data!.verified_status === 'verified',
        isMod: (mod.data?.length ?? 0) > 0,
        clubs: ((clubs.data ?? []) as unknown as Row[]).map((r) => ({ id: r.clubs.id, name: r.clubs.name, ...(r.role === 'member' ? {} : { role: 'admin' as const }) })),
        seed: undefined,
      };
    },
    async myContent() {
      return [];
    },
    async badges() {
      return { unreadDms: false, unreadNotices: 0 };
    },
  };
}
