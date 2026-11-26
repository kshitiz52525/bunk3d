// Poppin' rules: rotating ticket QR, check-in verification, team size, waitlist hold. Pure, no I/O.
// The QR signature is HMAC-SHA256(key = ticket secret, message = "ticketId:window"), first 128 bits as hex. It is
// written in plain TypeScript so the phone and the scanner can compute it offline. Postgres computes the same value
// with extensions.hmac (private.poppin_qr_sig); keep the two identical.

export const QR_ROTATE_MS = 60_000; // the code changes about every minute
/** A scanner accepts the current code and the one before it (clock drift, slow scan). */
export const QR_GRACE_WINDOWS = 1;
export const WAITLIST_HOLD_MS = 2 * 60 * 60 * 1000; // a freed spot is held 2 hours
export const TEAM_MIN = 2;
export const TEAM_MAX = 4;

export const ticketQrWindow = (nowMs: number) => Math.floor(nowMs / QR_ROTATE_MS);
/** Seconds until the code rotates, 1..60. */
export const ticketQrSecondsLeft = (nowMs: number) => Math.ceil((QR_ROTATE_MS - (nowMs % QR_ROTATE_MS)) / 1000) || 60;

function utf8(s: string): number[] {
  const out: number[] = [];
  for (const ch of s) {
    const c = ch.codePointAt(0)!;
    if (c < 0x80) out.push(c);
    else if (c < 0x800) out.push(0xc0 | (c >> 6), 0x80 | (c & 63));
    else if (c < 0x10000) out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
    else out.push(0xf0 | (c >> 18), 0x80 | ((c >> 12) & 63), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
  }
  return out;
}

const SHA256_K = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

function sha256(bytes: number[]): number[] {
  const rotr = (x: number, n: number) => (x >>> n) | (x << (32 - n));
  const data = bytes.slice();
  data.push(0x80);
  while (data.length % 64 !== 56) data.push(0);
  const bits = bytes.length * 8;
  const hi = Math.floor(bits / 0x100000000);
  for (const word of [hi, bits >>> 0]) data.push((word >>> 24) & 255, (word >>> 16) & 255, (word >>> 8) & 255, word & 255);

  const h = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
  const w = new Array<number>(64);
  for (let off = 0; off < data.length; off += 64) {
    for (let i = 0; i < 16; i++) w[i] = (data[off + 4 * i] << 24) | (data[off + 4 * i + 1] << 16) | (data[off + 4 * i + 2] << 8) | data[off + 4 * i + 3];
    for (let i = 16; i < 64; i++) {
      const s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      const s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) | 0;
    }
    let [a, b, c, d, e, f, g, k] = h;
    for (let i = 0; i < 64; i++) {
      const t1 = (k + (rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)) + ((e & f) ^ (~e & g)) + SHA256_K[i] + w[i]) | 0;
      const t2 = ((rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)) + ((a & b) ^ (a & c) ^ (b & c))) | 0;
      k = g; g = f; f = e; e = (d + t1) | 0; d = c; c = b; b = a; a = (t1 + t2) | 0;
    }
    [a, b, c, d, e, f, g, k].forEach((v, i) => { h[i] = (h[i] + v) | 0; });
  }
  return h.flatMap((v) => [(v >>> 24) & 255, (v >>> 16) & 255, (v >>> 8) & 255, v & 255]);
}

/** HMAC-SHA256 of two strings (both read as UTF-8), as 64 lowercase hex characters. */
export function hmacSha256Hex(key: string, message: string): string {
  let k = utf8(key);
  if (k.length > 64) k = sha256(k);
  const pad = (x: number) => Array.from({ length: 64 }, (_, i) => (k[i] ?? 0) ^ x);
  const inner = sha256(pad(0x36).concat(utf8(message)));
  return sha256(pad(0x5c).concat(inner)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

const sign = (secret: string, ticketId: string, win: number): string => hmacSha256Hex(secret, `${ticketId}:${win}`).slice(0, 32);

/** The string shown as a QR on the ticket. Computable offline from the ticket secret. */
export function ticketQrPayload(i: { ticketId: string; secret: string; nowMs: number }): string {
  const w = ticketQrWindow(i.nowMs);
  return `b3:${i.ticketId}:${w}:${sign(i.secret, i.ticketId, w)}`;
}

export type TicketQrCheck =
  | { ok: true; ticketId: string }
  | { ok: false; reason: 'malformed' | 'unknown_ticket' | 'bad_signature' | 'expired'; ticketId?: string; expiredMinutes?: number };

export function parseTicketQr(payload: string): { ticketId: string; win: number; sig: string } | null {
  const m = /^b3:([^:]+):(\d+):([0-9a-z]+)$/.exec(payload.trim());
  return m ? { ticketId: m[1], win: Number(m[2]), sig: m[3] } : null;
}

/** Verify a scanned code. `secretOf` returns the ticket secret (from the server, or from the scanner's offline snapshot). */
export function verifyTicketQr(i: { payload: string; secretOf: (ticketId: string) => string | undefined; nowMs: number }): TicketQrCheck {
  const p = parseTicketQr(i.payload);
  if (!p) return { ok: false, reason: 'malformed' };
  const secret = i.secretOf(p.ticketId);
  if (secret === undefined) return { ok: false, reason: 'unknown_ticket', ticketId: p.ticketId };
  if (sign(secret, p.ticketId, p.win) !== p.sig) return { ok: false, reason: 'bad_signature', ticketId: p.ticketId };
  const cur = ticketQrWindow(i.nowMs);
  if (p.win > cur + QR_GRACE_WINDOWS) return { ok: false, reason: 'bad_signature', ticketId: p.ticketId };
  if (p.win < cur - QR_GRACE_WINDOWS) {
    const expiredMinutes = Math.max(1, Math.floor((i.nowMs - (p.win + 1) * QR_ROTATE_MS) / 60_000));
    return { ok: false, reason: 'expired', ticketId: p.ticketId, expiredMinutes };
  }
  return { ok: true, ticketId: p.ticketId };
}

/** Team of 2-4 (the captain counts). Registration needs at least 2 accepted members. */
export const teamReady = (acceptedIncludingCaptain: number) => acceptedIncludingCaptain >= TEAM_MIN;
export const teamHasRoom = (membersIncludingInvited: number) => membersIncludingInvited < TEAM_MAX;

/** When a held waitlist spot lapses. */
export const waitlistHoldUntil = (offeredAtMs: number) => offeredAtMs + WAITLIST_HOLD_MS;
