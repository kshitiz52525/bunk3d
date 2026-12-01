import type { MyProfile, Notice, ProfileItem, PublicProfile, SearchResult, SearchType, Settings, YouApi } from '../contract';
import { currentUserId, fail, rpc, type AdapterDeps } from './common';

const initialsOf = (name: string) => name.split(/\s+/).filter(Boolean).map((w) => w[0]).slice(0, 2).join('').toUpperCase();

type Found = { notes: SearchResult[]; posts: SearchResult[]; events: SearchResult[]; clubs: SearchResult[] };

/** Profile, other profiles, notices, search and settings. Visibility is decided by the database. */
export function createSupabaseYou({ client }: AdapterDeps): YouApi {
  async function load() {
    const uid = await currentUserId(client);
    const [user, profile] = await Promise.all([
      client.from('users').select('karma, verified_status, campuses(name)').eq('id', uid).single(),
      client.from('profiles').select('name, username, degree, dept, year').eq('user_id', uid).maybeSingle(),
    ]);
    if (user.error) fail('me', user.error);
    if (profile.error) fail('me', profile.error);
    const u = user.data as unknown as { karma: number; verified_status: string; campuses: { name: string } | null };
    const name = profile.data?.name ?? 'Student';
    return {
      user: u,
      profile: profile.data,
      me: { id: uid, name, initials: initialsOf(name), username: profile.data?.username ?? 'student', campusName: u.campuses?.name ?? '' },
    };
  }

  return {
    async me() {
      return (await load()).me;
    },
    async badges() {
      // The DM dot comes from dm.unreadCount().
      return { unreadDms: false, unreadNotices: await rpc<number>(client, 'you_unread_notices') };
    },
    async myProfile(): Promise<MyProfile> {
      const { me, user, profile } = await load();
      const [clubs, mod] = await Promise.all([
        client.from('club_members').select('role, clubs(id, name)').eq('user_id', me.id).eq('state', 'joined'),
        client.from('campus_mods').select('user_id').eq('user_id', me.id),
      ]);
      if (clubs.error) fail('myProfile', clubs.error);
      type Row = { role: string; clubs: { id: string; name: string } };
      return {
        ...me,
        degree: profile?.degree ?? '', dept: profile?.dept ?? '', year: profile?.year ?? '',
        verified: user.verified_status === 'verified',
        isMod: (mod.data?.length ?? 0) > 0,
        karma: user.karma,
        clubs: ((clubs.data ?? []) as unknown as Row[]).map((r) => ({ id: r.clubs.id, name: r.clubs.name, ...(r.role === 'member' ? {} : { role: 'admin' as const }) })),
      };
    },
    myContent: (tab) => rpc<ProfileItem[]>(client, 'you_content', { p_tab: tab }),
    userProfile: (id) => rpc<PublicProfile>(client, 'you_profile', { p_user: id }),
    settings: () => rpc<Settings>(client, 'you_settings'),
    updateSettings: (patch) => rpc<Settings>(client, 'you_update_settings', { p_patch: patch }),
    requestAccountDeletion: () => rpc<Settings>(client, 'you_set_deletion', { p_on: true }),
    cancelAccountDeletion: () => rpc<Settings>(client, 'you_set_deletion', { p_on: false }),
    async notices(filter = 'All') {
      const all = await rpc<Notice[]>(client, 'you_notices');
      return all.filter((n) => filter === 'All' || n.kind === filter);
    },
    async markNoticeRead(id) {
      await rpc(client, 'you_mark_notice_read', { p_id: id });
    },
    async markAllNoticesRead() {
      await rpc(client, 'you_mark_notice_read', { p_id: null });
    },
    async search(query, type: SearchType = 'All') {
      const r = await rpc<Found>(client, 'you_search', { p_query: query });
      const want = (t: SearchType) => type === 'All' || type === t;
      return {
        query,
        notes: want('Notes') ? r.notes : [], posts: want('Posts') ? r.posts : [], events: want('Events') ? r.events : [], clubs: want('Clubs') ? r.clubs : [],
        notesTotal: r.notes.length, postsTotal: r.posts.length, eventsTotal: r.events.length, clubsTotal: r.clubs.length,
      };
    },
  };
}
