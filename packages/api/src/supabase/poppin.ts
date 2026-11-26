import type {
  Attendee, Certificate, CheckinResult, CheckinSnapshot, EventDetail, EventResults, EventSummary, HostCreateEventResult, HostEvent,
  PayResult, PoppinApi, Quote, RsvpResult, Team, TeamPreview, TeamResult, Ticket,
} from '../contract';
import { rpc, type AdapterDeps } from './common';

// Poppin' on Supabase. Seats, waitlist holds, prices, refunds, QR verification and host rights are all decided by the
// database (migration 20261126000210). The app can never mark a payment as paid: the confirm-ticket-payment Edge
// Function does that with the service role.

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const known = (id: string) => { if (!UUID.test(id)) throw new Error('not_found'); return id; };

type Order =
  | { ok: false; reason: 'hold_expired' | 'sold_out' }
  | { ok: true; paid: true; ticketId: string; paymentRef: string; paidPaise: number }
  | { ok: true; paid: false; paymentId: string; amountPaise: number };
type Confirmed =
  | { ok: true; ticketId: string; paymentRef: string; paidPaise: number }
  | { ok: false; reason: 'payment_failed' | 'hold_expired' | 'sold_out' };

export function createSupabasePoppin({ client }: AdapterDeps): PoppinApi {
  const call = <T,>(fn: string, args?: Record<string, unknown>) => rpc<T>(client, fn, args);
  /** For reads where an unknown id means "nothing". */
  const read = async <T,>(fn: string, id: string, arg = 'p_event'): Promise<T | null> => (UUID.test(id) ? call<T | null>(fn, { [arg]: id }) : null);

  return {
    events: (q) => call<EventSummary[]>('poppin_events', { p_when: q.when, p_category: q.category ?? null }),
    getEvent: (eventId) => read<EventDetail>('poppin_event', eventId),
    async rsvp(eventId) { return call<RsvpResult>('poppin_rsvp', { p_event: known(eventId) }); },
    async cancelRsvp(eventId) { return call<{ refundPaise: number }>('poppin_cancel_rsvp', { p_event: known(eventId) }); },
    ticket: (eventId) => read<Ticket>('poppin_ticket', eventId),
    myTickets: () => call<Ticket[]>('poppin_my_tickets'),
    myCertificates: () => call<Certificate[]>('poppin_my_certificates'),

    quote: (eventId) => read<Quote>('poppin_quote', eventId),
    async pay(eventId, method): Promise<PayResult> {
      const order = await call<Order>('poppin_create_order', { p_event: known(eventId), p_method: method });
      if (!order.ok) return order;
      if (order.paid) return { ok: true, ticketId: order.ticketId, paymentRef: order.paymentRef, paidPaise: order.paidPaise, provider: 'Razorpay' };
      // Razorpay is not connected yet. The function only succeeds where PAYMENT_TEST_MODE is set; anywhere else it
      // refuses and the student sees a failed payment (nothing was charged).
      const { data, error } = await client.functions.invoke<{ ok: boolean; result?: Confirmed }>('confirm-ticket-payment', { body: { paymentId: order.paymentId } });
      const r = data?.result;
      if (error || !r) return { ok: false, reason: 'payment_failed' };
      return r.ok ? { ok: true, ticketId: r.ticketId, paymentRef: r.paymentRef, paidPaise: r.paidPaise, provider: 'Razorpay' } : { ok: false, reason: r.reason };
    },

    myTeam: (eventId) => read<Team>('poppin_my_team', eventId),
    async createTeam(eventId, name) {
      if (!UUID.test(eventId)) return { ok: false, reason: 'not_team_event' };
      return call<TeamResult<Team>>('poppin_create_team', { p_event: eventId, p_name: name });
    },
    async inviteToTeam(teamId, username) {
      if (!UUID.test(teamId)) return { ok: false, reason: 'no_code' };
      return call<TeamResult<Team>>('poppin_invite', { p_team: teamId, p_username: username });
    },
    lookupTeamCode: (code) => call<TeamPreview | null>('poppin_lookup_team', { p_code: code }),
    joinTeam: (code) => call<TeamResult<{ ticketId: string }>>('poppin_join_team', { p_code: code }),
    async registerTeam(teamId) { return call('poppin_register_team', { p_team: known(teamId) }); },

    results: (eventId) => read<EventResults>('poppin_results', eventId),
    async rateEvent(eventId, stars) { await call('poppin_rate', { p_event: known(eventId), p_stars: Math.round(stars) }); },

    host: {
      listEvents: () => call<HostEvent[]>('poppin_host_events'),
      async getEvent(eventId) {
        if (!UUID.test(eventId)) return null;
        try { return await call<EventDetail>('poppin_host_event', { p_event: eventId }); }
        catch (e) { if (e instanceof Error && e.message === 'not_found') return null; throw e; }
      },
      createEvent: (input) => call<HostCreateEventResult>('poppin_host_create_event', { p_input: input }),
      async cancelEvent(eventId) { return call<{ refundedCount: number }>('poppin_host_cancel_event', { p_event: known(eventId) }); },
      async attendees(eventId) { return call<Attendee[]>('poppin_host_attendees', { p_event: known(eventId) }); },
      async checkinSnapshot(eventId) { return call<CheckinSnapshot>('poppin_host_snapshot', { p_event: known(eventId) }); },
      // Online scans are judged by the server's clock, so the optional `nowMs` is not sent.
      async verifyCheckin(eventId, payload) { return call<CheckinResult>('poppin_host_checkin', { p_event: known(eventId), p_payload: payload }); },
      async syncCheckins(eventId, records) { return call<CheckinResult[]>('poppin_host_sync', { p_event: known(eventId), p_records: records }); },
      async publishResults(eventId, input) { return call('poppin_host_publish_results', { p_event: known(eventId), p_input: input }); },
    },
  };
}
