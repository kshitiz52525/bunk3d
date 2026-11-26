import type {
  DiscoverApi, LocationShareState, MeetupDetail, MeetupSummary, MeetupVisibility, RadarMap, ReceivedInvite, SentInvite,
  ShareTarget, SparkCard, SparkPrefs, Spot, InviteQuota, InviteSpot, JoinState, SendInviteResult, StartShareResult, InviteReply,
} from '../contract';
import { rpc, type AdapterDeps } from './common';

// Discover on Supabase. Every rule (eligibility, quota, visibility, the exact spot, location rounding and expiry)
// is decided by the database functions in 20261126000400_discover.sql. This file only shapes and labels rows.

// ---- time labels (India time) ---------------------------------------------
const HOUR = 3_600_000;
const IST = 330 * 60_000;
const DAYS = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'];
const ist = (ts: number) => new Date(ts + IST);
const hour12 = (d: Date) => {
  const h = d.getUTCHours();
  return `${h % 12 || 12}${d.getUTCMinutes() ? ':' + String(d.getUTCMinutes()).padStart(2, '0') : ''} ${h < 12 ? 'AM' : 'PM'}`;
};
function dayLabel(ts: number, now: number) {
  const a = Math.floor((ts + IST) / 86_400_000), b = Math.floor((now + IST) / 86_400_000);
  return a === b ? 'TODAY' : a === b + 1 ? 'TOMORROW' : DAYS[ist(ts).getUTCDay()];
}
function whenLabel(startsAt: number, hours: number, now: number) {
  const s = hour12(ist(startsAt)), e = hour12(ist(startsAt + hours * HOUR));
  const start = s.slice(-2) === e.slice(-2) ? s.slice(0, -3) : s;
  return `${dayLabel(startsAt, now)} · ${start}–${e}`;
}
function shortWhen(startsAt: number, hours: number, now: number) {
  if (now >= startsAt && now < startsAt + hours * HOUR) return 'NOW';
  const s = ist(startsAt);
  const h = s.getUTCHours();
  return `${DAYS[s.getUTCDay()]} ${h % 12 || 12}${h < 12 ? 'A' : 'P'}`;
}

// ---- row shapes -------------------------------------------------------------
const flag = (seed: unknown): { seed?: true } => (seed ? { seed: true } : {});

type MeetupRow = {
  id: string; title: string; area: string; hostName: string; visibility: MeetupVisibility; startsAt: number;
  durationHours: number; going: number; max: number; tint: string; seed: boolean;
};
function summary(m: MeetupRow, now: number): MeetupSummary {
  const approval = m.visibility === 'campus' ? 'open to campus' : m.visibility === 'clubs' ? 'clubs only' : 'close connections';
  return {
    id: m.id, title: m.title, meta: `${m.area} · ${m.hostName} · ${approval}`, when: shortWhen(m.startsAt, m.durationHours, now),
    going: m.going >= 8 && m.max >= 8 ? `${m.going}/${m.max}` : `${m.going} going`, tint: m.tint, ...flag(m.seed),
  };
}

type ReceivedRow = Omit<ReceivedInvite, 'reply' | 'seed' | 'message'> & {
  fromId: string; message: string | null; replyKind: InviteReply | null; suggestedTime: string | null; seed: boolean;
};
type SentRow = Omit<SentInvite, 'suggestedTime' | 'seed'> & { suggestedTime: string | null; seed: boolean };

export function createSupabaseDiscover({ client }: AdapterDeps): DiscoverApi {
  const call = <T,>(fn: string, args?: Record<string, unknown>) => rpc<T>(client, fn, args);

  return {
    sparkPrefs: () => call<SparkPrefs>('spark_prefs_get'),
    updateSparkPrefs: (patch) => call<SparkPrefs>('spark_prefs_update', { p_patch: patch }),
    async sparkDeck(intent) {
      const rows = await call<(Omit<SparkCard, 'seed'> & { seed: boolean })[]>('spark_deck', { p_intent: intent });
      return rows.map(({ seed, ...c }) => ({ ...c, ...flag(seed) }));
    },
    async sparkPass(cardId) { await call('spark_pass', { p_id: cardId }); },
    async sparkConnect(cardId) { await call('spark_connect', { p_id: cardId }); return { ok: true }; },

    inviteQuota: () => call<InviteQuota>('spark_invite_quota'),
    inviteSpots: () => call<InviteSpot[]>('spark_invite_spots'),
    sendInvite: (i) => call<SendInviteResult>('spark_send_invite', {
      p_to: i.toId, p_plan: i.plan, p_spot: i.spot, p_time: i.time, p_message: i.message ?? null,
    }),
    async invites() {
      const r = await call<{ received: ReceivedRow[]; sent: SentRow[] }>('spark_invites_list');
      return {
        received: r.received.map(({ fromId: _from, message, replyKind, suggestedTime, seed, ...i }): ReceivedInvite => ({
          ...i,
          ...(message ? { message } : {}),
          ...(replyKind ? { reply: { kind: replyKind, suggestedTime: suggestedTime ?? undefined } } : {}),
          ...flag(seed),
        })),
        sent: r.sent.map(({ suggestedTime, seed, ...i }): SentInvite => ({ ...i, ...(suggestedTime ? { suggestedTime } : {}), ...flag(seed) })),
      };
    },
    async respondInvite(id, reply, suggestedTime) {
      await call('spark_respond_invite', { p_id: id, p_reply: reply, p_suggested_time: suggestedTime ?? null });
    },

    async radar(category = 'All'): Promise<RadarMap> {
      const r = await call<Omit<RadarMap, 'meetups' | 'pins'> & { pins: (RadarMap['pins'][number] & { seed?: boolean })[]; meetups: MeetupRow[]; now: number }>(
        'radar_map', { p_category: category });
      return {
        center: r.center,
        pins: r.pins.map(({ seed, ...p }) => ({ ...p, ...flag(seed) })),
        meetups: r.meetups.map((m) => summary(m, r.now)),
        you: r.you,
      };
    },
    async spot(id): Promise<Spot> {
      const r = await call<Omit<Spot, 'deal' | 'meetups' | 'priceBand' | 'seed'> & {
        priceBand: string | null; dealTitle: string | null; meetups: MeetupRow[]; seed: boolean; now: number;
      }>('spot_detail', { p_id: id });
      const { priceBand, dealTitle, meetups, seed, now, ...s } = r;
      return {
        ...s,
        ...(priceBand ? { priceBand } : {}),
        ...(dealTitle ? { deal: { title: dealTitle, sponsored: true as const } } : {}),
        meetups: meetups.map((m) => summary(m, now)),
        ...flag(seed),
      };
    },
    async saveSpot(id, saved) { await call('save_spot', { p_id: id, p_saved: saved }); },
    async voteSpotTag(id, label, on) { await call('vote_spot_tag', { p_id: id, p_label: label, p_on: on }); },
    async createMeetup(i) {
      const id = await call<string>('create_meetup', {
        p_title: i.title, p_spot: i.spotId, p_starts_at: new Date(i.startsAt).toISOString(),
        p_duration_hours: i.durationHours, p_visibility: i.visibility, p_max: i.max,
      });
      return { id };
    },
    async meetup(id): Promise<MeetupDetail> {
      const r = await call<Omit<MeetupDetail, 'whenLabel' | 'description' | 'seed'> & {
        description: string | null; durationHours: number; seed: boolean; now: number;
      }>('meetup_detail', { p_id: id });
      const { description, durationHours, seed, now, ...m } = r;
      return {
        ...m,
        ...(description ? { description } : {}),
        whenLabel: whenLabel(m.startsAt, durationHours, now),
        ...flag(seed),
      };
    },
    async requestJoinMeetup(id) { return { joinState: await call<JoinState>('request_join_meetup', { p_id: id }) }; },

    locationSharing: () => call<LocationShareState>('location_sharing'),
    shareTargets: () => call<ShareTarget[]>('share_targets'),
    setGhost: (on) => call<LocationShareState>('set_ghost', { p_on: on }),
    // The exact position goes only to the database function, which rounds it before storing anything.
    startLocationShare: (i) => call<StartShareResult>('start_location_share', {
      p_person_ids: i.personIds, p_minutes: i.minutes, p_lat: i.position?.lat ?? null, p_lng: i.position?.lng ?? null,
    }),
    extendLocationShare: () => call<LocationShareState>('extend_location_share'),
    stopLocationShare: () => call<LocationShareState>('stop_location_share'),
  };
}
