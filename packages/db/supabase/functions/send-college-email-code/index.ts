// Sends a 6-digit college email code. The signed-in student calls this; the code is generated and
// stored hashed by the database, and is never returned to the caller.
//
// Secrets: RESEND_API_KEY and EMAIL_FROM to really send. EMAIL_TEST_MODE=true (staging only) uses the
// fixed code 123456 and sends no email. Production must never set EMAIL_TEST_MODE.
import { createClient } from 'npm:@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ ok: false, error: 'method_not_allowed' }, 405);

  const url = Deno.env.get('SUPABASE_URL')!;
  const userClient = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, {
    global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
  });
  const { data: auth } = await userClient.auth.getUser();
  if (!auth.user) return json({ ok: false, error: 'not_authenticated' }, 401);

  const body = await req.json().catch(() => null);
  const local = String(body?.local ?? '').trim().toLowerCase();
  if (!/^[a-z0-9._%+-]{1,64}$/.test(local)) return json({ ok: false, error: 'invalid_email' }, 400);

  const testMode = Deno.env.get('EMAIL_TEST_MODE') === 'true';
  const resendKey = Deno.env.get('RESEND_API_KEY');
  if (!testMode && !resendKey) return json({ ok: false, error: 'email_not_configured' }, 503);

  const code = testMode ? '123456' : String(crypto.getRandomValues(new Uint32Array(1))[0] % 1_000_000).padStart(6, '0');

  const admin = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data: email, error } = await admin.rpc('start_email_verification', { p_user: auth.user.id, p_local: local, p_code: code });
  if (error) {
    const m = error.message ?? '';
    if (m.includes('rate_limited')) return json({ ok: false, error: 'rate_limited' }, 429);
    if (m.includes('email_not_available') || m.includes('invalid_email')) return json({ ok: false, error: 'email_not_available' }, 400);
    return json({ ok: false, error: 'failed' }, 500);
  }

  if (!testMode) {
    const res = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: { Authorization: `Bearer ${resendKey}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        from: Deno.env.get('EMAIL_FROM') ?? 'Bunk3d <no-reply@bunk3d.app>',
        to: [email],
        subject: 'Your Bunk3d code',
        text: `Your Bunk3d code is ${code}. It works for 10 minutes. If you did not ask for it, ignore this email.`,
      }),
    });
    if (!res.ok) return json({ ok: false, error: 'email_send_failed' }, 502);
  }
  return json({ ok: true });
});
