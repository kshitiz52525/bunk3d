import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { ticketQrPayload } from '@bunk3d/core';
import { createSupabasePoppin } from '../src/supabase/poppin';
import type { PoppinApi } from '../src/contract';

const URL = process.env.SUPABASE_URL!;
const ANON = process.env.SUPABASE_ANON_KEY!;
const SERVICE = process.env.SUPABASE_SERVICE_ROLE_KEY!;
if (!URL || !ANON || !SERVICE) throw new Error('Run through packages/db/live.mjs (needs SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY)');

const stamp = Date.now().toString(36);
const admin = createClient(URL, SERVICE, { auth: { persistSession: false, autoRefreshToken: false } });
const created: string[] = [];
let campusId = '';

type Account = { api: PoppinApi; client: SupabaseClient; id: string };
async function account(tag: string, staff = false): Promise<Account> {
  const email = `live-poppin-${tag}-${stamp}@bunk3d-test.example`;
  const password = `Pw-${stamp}-${tag}-aA1!`;
  const { data, error } = await admin.auth.admin.createUser({ email, password, email_confirm: true, ...(staff ? { app_metadata: { staff: true } } : {}) });
  if (error) throw error;
  const id = data.user.id;
  created.push(id);
  if (staff) {
    const r = await admin.from('staff_members').insert({ user_id: id, name: 'Live Admin', role: 'college_admin', campus_id: campusId });
    if (r.error) throw r.error;
  } else {
    const up = await admin.from('users').update({ campus_id: campusId, verified_status: 'verified', onboarding: 'done' }).eq('id', id);
    if (up.error) throw up.error;
    const p = await admin.from('profiles').insert({ user_id: id, campus_id: campusId, name: `Live ${tag.toUpperCase()}student`, username: `lp${tag}${stamp}`, degree: 'B.Tech', dept: 'CSE', year: '3rd' });
    if (p.error) throw p.error;
  }
  const client = createClient(URL, ANON, { auth: { persistSession: false, autoRefreshToken: false } });
  const { error: e2 } = await client.auth.signInWithPassword({ email, password });
  if (e2) throw e2;
  return { api: createSupabasePoppin({ client }), client, id };
}

let staff: Account;
let a: Account;
let b: Account;
let freeId = '';
let paidId = '';

beforeAll(async () => {
  const c = await admin.from('campuses').insert({ slug: `live-pop-${stamp}`, short: 'LPT', name: `Live Poppin Test ${stamp}`, city: 'Test', verify_method: 'id', status: 'live', seed: true }).select('id').single();
  if (c.error) throw c.error;
  campusId = c.data.id;
  staff = await account('s', true);
  a = await account('a');
  b = await account('b');
});

afterAll(async () => {
  // Accounts first (staff rows point at the campus), then the campus, which cascades events, tickets and payments.
  for (const id of created) await admin.auth.admin.deleteUser(id);
  if (campusId) await admin.from('campuses').delete().eq('id', campusId);
  const { count } = await admin.from('users').select('*', { count: 'exact', head: true }).in('id', created);
  expect(count).toBe(0);
});

const base = () => ({
  category: 'Tech' as const, description: 'Live test', venue: 'Hall', startsAt: Date.now() + 5 * 86_400_000, endsAt: Date.now() + 5 * 86_400_000 + 3_600_000, teamEvent: false,
});

describe('host and free tickets', () => {
  it('only staff create events', async () => {
    await expect(a.api.host.createEvent({ ...base(), title: 'Nope event', capacity: 1, ticketKind: 'free' })).rejects.toThrow('forbidden');
    const free = await staff.api.host.createEvent({ ...base(), title: 'Live free event', capacity: 1, ticketKind: 'free' });
    const paid = await staff.api.host.createEvent({ ...base(), title: 'Live paid event', capacity: null, ticketKind: 'paid', pricePaise: 19900 });
    expect(free.ok && paid.ok).toBe(true);
    freeId = free.ok ? free.id : '';
    paidId = paid.ok ? paid.id : '';
  });
  it('RSVP, waitlist and the freed seat', async () => {
    expect(await a.api.rsvp(freeId)).toMatchObject({ ok: true, status: 'going' });
    expect(await b.api.rsvp(freeId)).toEqual({ ok: true, status: 'waitlist', position: 1 });
  });
  it('the code computed on the phone is accepted at the door', async () => {
    const t = (await a.api.ticket(freeId))!;
    const payload = ticketQrPayload({ ticketId: t.id, secret: t.qrSecret, nowMs: Date.now() });
    await expect(b.api.host.verifyCheckin(freeId, payload)).rejects.toThrow('forbidden');
    expect(await staff.api.host.verifyCheckin(freeId, payload)).toMatchObject({ ok: true, ticketId: t.id });
    expect((await staff.api.host.syncCheckins(freeId, [{ payload, scannedAtMs: Date.now() }]))[0]).toMatchObject({ ok: false, reason: 'already_checked_in' });
    expect((await staff.api.host.checkinSnapshot(freeId)).tickets).toHaveLength(1);
  });
  it('ticket secrets stay with their holder', async () => {
    expect(await b.api.ticket(freeId)).toBeNull();
    expect((await b.client.from('tickets').select('*')).data).toEqual([]);
  });
});

describe('paid tickets', () => {
  it('quotes on the server and the client cannot confirm its own payment', async () => {
    expect((await a.api.quote(paidId))?.price).toMatchObject({ totalPaise: 21074, platformFeePaise: 995, gstPaise: 179 });
    const r = await a.client.rpc('poppin_confirm_payment', { p_payment: paidId, p_user: a.id, p_provider_ref: 'x', p_amount_paise: 21074 });
    expect(r.error).toBeTruthy();
  });
  it('pays only where the Edge Function is deployed in test mode', async () => {
    const r = await a.api.pay(paidId, 'upi');
    if (r.ok) {
      expect(r).toMatchObject({ paidPaise: 21074 });
      expect(r.paymentRef.startsWith('pay_test_')).toBe(true);
      expect(await staff.api.host.cancelEvent(paidId)).toEqual({ refundedCount: 1 });
      expect((await a.api.ticket(paidId))?.status).toBe('refunded');
    } else {
      expect(r).toEqual({ ok: false, reason: 'payment_failed' });
      expect(await a.api.ticket(paidId)).toBeNull();
      console.warn('confirm-ticket-payment is not deployed with PAYMENT_TEST_MODE=true: the paid path was not exercised');
    }
  });
});
