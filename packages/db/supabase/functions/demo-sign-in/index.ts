// DEMO / STAGING ONLY. Signs a student in with a fixed dummy code instead of a real SMS or email OTP.
//
// Secrets: DEMO_OTP (the 6-digit code) and DEMO_SALT (long random string). Without both the function is off.
// Production must never set them. To switch demo sign-in off: supabase secrets unset DEMO_OTP
//
// Safety: demo accounts live in their own namespace. The auth address is a salted hash of the phone or email, so
// the dummy code can never open an account that was created any other way, and the real number or email is not
// stored. No message is ever sent.
import { createClient } from 'npm:@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ ok: false, error: 'method_not_allowed' }, 405);

  const otp = Deno.env.get('DEMO_OTP') ?? '';
  const salt = Deno.env.get('DEMO_SALT') ?? '';
  if (!/^\d{6}$/.test(otp) || salt.length < 32) return json({ ok: false, error: 'demo_off' }, 503);

  const body = await req.json().catch(() => null);
  const identifier = String(body?.identifier ?? '').trim().toLowerCase();
  const code = String(body?.code ?? '');
  const isPhone = /^\+91\d{10}$/.test(identifier);
  const isEmail = identifier.length <= 200 && /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(identifier);
  if (!isPhone && !isEmail) return json({ ok: false, error: 'invalid_identifier' }, 400);
  // A wrong code is an ordinary answer, not a failure, so the app can count tries.
  if (code !== otp) return json({ ok: false, error: 'wrong' });

  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(salt), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const mac = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(identifier));
  const email = `demo-${[...new Uint8Array(mac)].slice(0, 16).map((b) => b.toString(16).padStart(2, '0')).join('')}@demo.bunk3d.invalid`;

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
  const created = await admin.auth.admin.createUser({ email, email_confirm: true, app_metadata: { demo: true } });
  if (created.error && created.error.code !== 'email_exists') return json({ ok: false, error: 'failed' }, 500);
  const link = await admin.auth.admin.generateLink({ type: 'magiclink', email });
  if (link.error || link.data.user?.app_metadata?.demo !== true) return json({ ok: false, error: 'failed' }, 500);
  // The app exchanges this one-time hash for a session.
  return json({ ok: true, tokenHash: link.data.properties.hashed_token });
});
