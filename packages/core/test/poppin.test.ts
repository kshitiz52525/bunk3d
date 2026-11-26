import { createHmac } from 'node:crypto';
import { describe, expect, it } from 'vitest';
import { hmacSha256Hex, QR_ROTATE_MS, ticketQrPayload, ticketQrSecondsLeft, ticketQrWindow, teamHasRoom, teamReady, verifyTicketQr, waitlistHoldUntil, WAITLIST_HOLD_MS } from '../src';

const T0 = 1_800_000_000_000;
const secrets: Record<string, string> = { t1: 'sec-1', t2: 'sec-2' };
const secretOf = (id: string) => secrets[id];

describe('rotating ticket QR', () => {
  it('is stable inside a minute and changes after it', () => {
    const w0 = ticketQrWindow(T0) * QR_ROTATE_MS;
    const a = ticketQrPayload({ ticketId: 't1', secret: 'sec-1', nowMs: w0 + 1 });
    expect(ticketQrPayload({ ticketId: 't1', secret: 'sec-1', nowMs: w0 + QR_ROTATE_MS - 1 })).toBe(a);
    expect(ticketQrPayload({ ticketId: 't1', secret: 'sec-1', nowMs: w0 + QR_ROTATE_MS })).not.toBe(a);
  });
  it('counts down to the next rotation', () => {
    const w0 = ticketQrWindow(T0) * QR_ROTATE_MS;
    expect(ticketQrSecondsLeft(w0)).toBe(60);
    expect(ticketQrSecondsLeft(w0 + 42_000)).toBe(18);
  });
  it('verifies a fresh code', () => {
    const p = ticketQrPayload({ ticketId: 't1', secret: 'sec-1', nowMs: T0 });
    expect(verifyTicketQr({ payload: p, secretOf, nowMs: T0 + 5_000 })).toEqual({ ok: true, ticketId: 't1' });
  });
  it('accepts the previous window (grace) but not older', () => {
    const p = ticketQrPayload({ ticketId: 't1', secret: 'sec-1', nowMs: T0 });
    expect(verifyTicketQr({ payload: p, secretOf, nowMs: T0 + QR_ROTATE_MS }).ok).toBe(true);
    const old = verifyTicketQr({ payload: p, secretOf, nowMs: T0 + 5 * QR_ROTATE_MS });
    expect(old).toMatchObject({ ok: false, reason: 'expired' });
    expect(old.ok === false && old.expiredMinutes).toBeGreaterThanOrEqual(3);
  });
  it('rejects forged, other-secret, malformed and unknown codes', () => {
    const p = ticketQrPayload({ ticketId: 't1', secret: 'sec-1', nowMs: T0 });
    expect(verifyTicketQr({ payload: p.slice(0, -1) + (p.endsWith('a') ? 'b' : 'a'), secretOf, nowMs: T0 })).toMatchObject({ reason: 'bad_signature' });
    expect(verifyTicketQr({ payload: ticketQrPayload({ ticketId: 't1', secret: 'sec-2', nowMs: T0 }), secretOf, nowMs: T0 })).toMatchObject({ reason: 'bad_signature' });
    expect(verifyTicketQr({ payload: 'hello', secretOf, nowMs: T0 })).toMatchObject({ reason: 'malformed' });
    expect(verifyTicketQr({ payload: ticketQrPayload({ ticketId: 'zz', secret: 'x', nowMs: T0 }), secretOf, nowMs: T0 })).toMatchObject({ reason: 'unknown_ticket' });
  });
  it('rejects a code from the future', () => {
    const p = ticketQrPayload({ ticketId: 't1', secret: 'sec-1', nowMs: T0 + 10 * QR_ROTATE_MS });
    expect(verifyTicketQr({ payload: p, secretOf, nowMs: T0 })).toMatchObject({ ok: false, reason: 'bad_signature' });
  });
});

describe('QR signature', () => {
  it('is real HMAC-SHA256 (checked against node:crypto, including long keys and non-ASCII)', () => {
    const cases: [string, string][] = [
      ['Jefe', 'what do ya want for nothing?'], ['', ''], ['k', 'a'.repeat(55)], ['k', 'a'.repeat(56)], ['k', 'a'.repeat(64)], ['k', 'a'.repeat(1000)],
      ['x'.repeat(64), 'm'], ['x'.repeat(131), 'long key'], ['कुंजी-€', 'संदेश \u{1F600}'],
    ];
    for (const [k, m] of cases) expect(hmacSha256Hex(k, m)).toBe(createHmac('sha256', k).update(m).digest('hex'));
    expect(hmacSha256Hex('Jefe', 'what do ya want for nothing?')).toBe('5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843'); // RFC 4231
  });
  // The same vector is asserted in packages/db/tests/021_poppin.sql against private.poppin_qr_sig.
  it('produces the same ticket code as the database', () => {
    expect(ticketQrPayload({ ticketId: 'b2000000-0000-0000-0000-0000000000f1', secret: 'b2-shared-vector-secret', nowMs: 30_000_000 * QR_ROTATE_MS }))
      .toBe('b3:b2000000-0000-0000-0000-0000000000f1:30000000:64a91d7557f893e83f1867b9cd75897e');
  });
});

describe('teams and waitlist', () => {
  it('teams are 2 to 4', () => {
    expect(teamReady(1)).toBe(false);
    expect(teamReady(2)).toBe(true);
    expect(teamHasRoom(3)).toBe(true);
    expect(teamHasRoom(4)).toBe(false);
  });
  it('a freed spot is held for 2 hours', () => expect(waitlistHoldUntil(T0) - T0).toBe(WAITLIST_HOLD_MS));
});
