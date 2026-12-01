import { decideOtp, type OtpAttemptState } from '@bunk3d/core';
import type { SupabaseClient } from '@supabase/supabase-js';
import type { IdentityApi, MembershipState, OnboardingDraft, Session } from '../contract';

export type SupabaseIdentityOptions = {
  client: SupabaseClient;
  /** Country code for phone numbers; the app is India only. */
  countryCode?: string;
  /**
   * Native OAuth: open `authUrl` in a browser and resolve with the URL it redirects back to (or null if the user
   * cancelled). Leave undefined on web, where Supabase redirects the whole page.
   */
  openOAuth?: (authUrl: string, redirectTo: string) => Promise<string | null>;
  /** Where Google should send the user back to. */
  oauthRedirectTo: string;
  /** Demo / staging only: check codes with the `demo-sign-in` function. No SMS or email is sent and Google is off. */
  demoOtp?: boolean;
  /** Called with every session change so mock slices for not-yet-migrated domains can mirror it. */
  onSession?: (session: Session | null, profile: MirroredProfile | null) => void;
};

export type MirroredProfile = { name: string; username: string; degree?: string; dept?: string; year?: string };

type UserRow = {
  campus_id: string | null;
  verified_status: Session['verified'];
  onboarding: Session['onboarding'];
  campuses: { wave: number } | null;
};

const fail = (what: string, e: { message?: string } | null): never => {
  throw new Error(`${what}: ${e?.message ?? 'unknown error'}`);
};

/** Real identity, onboarding and verification on Supabase. Implements the same contract as the mock. */
export function createSupabaseIdentity(o: SupabaseIdentityOptions): IdentityApi {
  const { client } = o;
  const cc = o.countryCode ?? '+91';
  const listeners = new Set<() => void>();
  let session: Session | null = null;
  let attempts: OtpAttemptState = { wrong: 0, lockedUntil: null };

  const emit = () => listeners.forEach((l) => l());
  const set = (s: Session | null, p: MirroredProfile | null) => {
    session = s;
    o.onSession?.(s, p); // mirror first so mirrored slices are ready when listeners run
    emit();
  };

  /** Rebuild the app Session from the signed-in user's rows. */
  async function refresh(): Promise<Session | null> {
    const { data: auth } = await client.auth.getUser();
    const user = auth.user;
    if (!user) { set(null, null); return null; }
    const { data, error } = await client.from('users').select('campus_id, verified_status, onboarding, campuses(wave)').eq('id', user.id).maybeSingle();
    if (error) fail('Could not load your account', error);
    const row = data as unknown as UserRow | null;
    if (!row) { set(null, null); return null; } // a staff or half-created account: not a student
    const { data: prof } = await client.from('profiles').select('name, username, degree, dept, year').eq('user_id', user.id).maybeSingle();
    const next: Session = {
      userId: user.id,
      phone: user.phone || undefined,
      campusId: row.campus_id,
      verified: row.verified_status,
      onboarding: row.onboarding,
      wave: (row.campuses?.wave ?? 1) as Session['wave'],
    };
    set(next, prof ? { name: prof.name, username: prof.username, degree: prof.degree, dept: prof.dept, year: prof.year } : null);
    return next;
  }

  const readyPromise = (async () => {
    try { await refresh(); } catch { set(null, null); }
    client.auth.onAuthStateChange((event) => {
      if (event === 'SIGNED_OUT') set(null, null);
      // Deferred: calling Supabase from inside this callback can freeze the client's auth lock.
      else if (event === 'SIGNED_IN' || event === 'USER_UPDATED') setTimeout(() => void refresh().catch(() => {}), 0);
    });
  })();

  const rpc = async <T,>(fn: string, args?: Record<string, unknown>): Promise<T> => {
    const { data, error } = await client.rpc(fn, args);
    if (error) fail(fn, error);
    return data as T;
  };

  const phoneOf = (digits: string) => `${cc}${digits.replace(/\D/g, '')}`;

  const isEmail = (identifier: string) => identifier.includes('@');
  const realVerify = (identifier: string, code: string) =>
    client.auth.verifyOtp(isEmail(identifier) ? { email: identifier, token: code, type: 'email' } : { phone: phoneOf(identifier), token: code, type: 'sms' });

  /** True when the dummy code was right and the session is now set. Throws if the demo sign-in itself failed. */
  async function demoVerify(identifier: string, code: string) {
    const { data, error } = await client.functions.invoke('demo-sign-in', { body: { identifier: isEmail(identifier) ? identifier : phoneOf(identifier), code } });
    if (error) fail('demoSignIn', error);
    if (data?.error === 'wrong') return false;
    if (!data?.tokenHash) fail('demoSignIn', { message: data?.error });
    const { error: e2 } = await client.auth.verifyOtp({ token_hash: data.tokenHash, type: 'email' });
    if (e2) fail('demoSignIn', e2);
    return true;
  }

  async function afterSignIn() {
    const s = await refresh();
    if (!s) throw new Error('This account is not a student account');
    return s;
  }

  return {
    auth: {
      ready: () => readyPromise,
      getSession: () => session,
      subscribe(fn) { listeners.add(fn); return () => listeners.delete(fn); },

      async sendOtp(identifier) {
        if (o.demoOtp) return { ok: true };
        const { error } = await client.auth.signInWithOtp(isEmail(identifier) ? { email: identifier } : { phone: phoneOf(identifier) });
        if (error) fail('sendOtp', error);
        return { ok: true };
      },

      // Supabase rate-limits codes server side. The tries counter is only so the screen can show "2 tries left".
      async verifyOtp(identifier, code) {
        const gate = decideOtp(attempts, true, Date.now());
        if (!gate.decision.ok && gate.decision.reason === 'locked') return gate.decision;
        const correct = o.demoOtp ? await demoVerify(identifier, code) : !(await realVerify(identifier, code)).error;
        const { decision, next } = decideOtp(attempts, correct, Date.now());
        attempts = next;
        if (!decision.ok) return decision;
        return { ok: true, session: await afterSignIn() };
      },

      async signInWithGoogle() {
        if (o.demoOtp) throw new Error('google_not_configured');
        const { data, error } = await client.auth.signInWithOAuth({
          provider: 'google',
          options: { redirectTo: o.oauthRedirectTo, skipBrowserRedirect: !!o.openOAuth },
        });
        if (error) fail('signInWithGoogle', error);
        if (!o.openOAuth) return new Promise(() => {}); // web: the page is leaving; the session arrives on return
        if (!data.url) fail('signInWithGoogle', { message: 'no sign-in address returned' });
        const back = await o.openOAuth(data.url as string, o.oauthRedirectTo);
        if (!back) throw new Error('Sign in was cancelled');
        const frag = new URLSearchParams(back.split('#')[1] ?? back.split('?')[1] ?? '');
        const access = frag.get('access_token');
        const refreshTok = frag.get('refresh_token');
        if (access && refreshTok) {
          const { error: e2 } = await client.auth.setSession({ access_token: access, refresh_token: refreshTok });
          if (e2) fail('signInWithGoogle', e2);
        } else if (frag.get('code')) {
          const { error: e2 } = await client.auth.exchangeCodeForSession(frag.get('code')!);
          if (e2) fail('signInWithGoogle', e2);
        } else throw new Error('Google did not return a session');
        return { ok: true, session: await afterSignIn() };
      },

      async signOut() {
        await client.auth.signOut();
        set(null, null);
      },
    },

    campuses: {
      async listLive(query) {
        const q = query.trim().replace(/[%_\\]/g, (c) => `\\${c}`);
        let req = client.from('campuses').select('id, short, name, city, verify_method, email_domains, tint').eq('status', 'live').order('name');
        if (q) req = req.ilike('name', `%${q}%`);
        const { data, error } = await req;
        if (error) fail('listLive', error);
        return (data ?? []).map((c) => ({
          id: c.id, short: c.short, name: c.name, city: c.city, tint: c.tint,
          verifyMethod: c.verify_method as 'email' | 'id',
          emailDomain: c.email_domains?.[0],
        }));
      },
      async select(campusId) {
        await rpc('select_campus', { p_campus: campusId });
        await refresh();
      },
      async requestWaitlist(college) {
        const rows = await rpc<{ college: string; count: number; target: number }[]>('request_waitlist', { p_college: college });
        const r = rows[0];
        return { college: r.college, count: r.count, target: r.target };
      },
    },

    verification: {
      async sendEmailCode(localPart) {
        const { data, error } = await client.functions.invoke('send-college-email-code', { body: { local: localPart } });
        if (error) {
          let detail = '';
          try { detail = JSON.stringify(await (error as { context?: Response }).context?.json()); } catch { /* no body */ }
          fail('sendEmailCode', { message: `${error.message} ${detail}` });
        }
        if (!data?.ok) fail('sendEmailCode', { message: 'not accepted' });
        return { ok: true };
      },
      async verifyEmailCode(code) {
        const r = await rpc<string>('verify_email_code', { p_code: code });
        if (r === 'ok') { await refresh(); return { ok: true }; }
        return { ok: false, reason: r === 'expired' || r === 'locked' || r === 'email_in_use' ? r : 'wrong' };
      },
      async submitId(photo) {
        const { data: auth } = await client.auth.getUser();
        if (!auth.user) throw new Error('Not signed in');
        const blob = await (await fetch(photo.uri)).blob();
        const ext = photo.contentType === 'image/png' ? 'png' : photo.contentType === 'image/webp' ? 'webp' : 'jpg';
        const path = `${auth.user.id}/${Date.now()}.${ext}`;
        const up = await client.storage.from('id-photos').upload(path, blob, { contentType: photo.contentType, upsert: false });
        if (up.error) fail('upload', up.error);
        await rpc('submit_id_verification', { p_path: path });
        await refresh();
        return { ok: true };
      },
    },

    onboarding: {
      async getDraft() {
        const { data: auth } = await client.auth.getUser();
        const uid = auth.user?.id;
        if (!uid) return { profile: {}, interests: [], goals: [], clubs: {}, followNotices: true } satisfies OnboardingDraft;
        const [prof, mem, usr] = await Promise.all([
          client.from('profiles').select('name, username, degree, dept, year, interests, goals').eq('user_id', uid).maybeSingle(),
          client.from('club_members').select('club_id, state').eq('user_id', uid),
          client.from('users').select('follow_notices').eq('id', uid).maybeSingle(),
        ]);
        const p = prof.data;
        const clubs: Record<string, MembershipState> = {};
        for (const m of mem.data ?? []) clubs[m.club_id] = m.state as MembershipState;
        return {
          profile: p ? { name: p.name, username: p.username, degree: p.degree, dept: p.dept, year: p.year } : {},
          interests: p?.interests ?? [],
          goals: p?.goals ?? [],
          clubs,
          followNotices: usr.data?.follow_notices ?? true,
        };
      },
      async isUsernameFree(username) {
        return rpc<boolean>('is_username_free', { p_username: username });
      },
      async saveProfile(input) {
        const r = await rpc<string>('save_profile', {
          p_name: input.name, p_username: input.username, p_degree: input.degree, p_dept: input.dept, p_year: input.year, p_dob: input.dob,
        });
        await refresh();
        if (r === 'ok') return { ok: true };
        if (r === 'underage') return { ok: false, reason: 'underage' };
        return { ok: false, reason: 'invalid' }; // invalid or username taken
      },
      async saveInterests(interests, goals) {
        await rpc('save_interests', { p_interests: interests, p_goals: goals });
        await refresh();
      },
      async listClubs() {
        const rows = await rpc<{ id: string; short: string; name: string; category: string; members: number; join_mode: 'open' | 'approval'; tint: string }[]>('list_my_campus_clubs');
        return rows.map((c) => ({ id: c.id, short: c.short, name: c.name, category: c.category, members: c.members, join: c.join_mode, tint: c.tint }));
      },
      async setClubMembership(clubId, joined) {
        return rpc<MembershipState>('set_club_membership', { p_club: clubId, p_join: joined });
      },
      async setFollowNotices(follow) {
        await rpc('set_follow_notices', { p_follow: follow });
      },
      async acceptGuidelines() {
        await rpc('accept_guidelines');
        await refresh();
      },
    },
  };
}
