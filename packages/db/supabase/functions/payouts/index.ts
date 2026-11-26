// Stands in for the payout provider (RazorpayX has no keys yet). It only does anything when the secret
// PAYOUT_TEST_MODE=true (staging only; never set it on production). No money moves.
//
//   { action: 'penny_drop' }                                  signed-in student: confirms the Rs 1 test credit on
//                                                             their own pending UPI id (ids starting "fail" are refused)
//   { action: 'simulate' }                                    marks every queued withdrawal as sent
//   { action: 'simulate', withdrawalId, status: 'paid'|'returned' }   settles one withdrawal
//
// 'simulate' needs the header x-payout-secret = PAYOUT_SIM_SECRET, so a student can never mark themself paid.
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
  if (Deno.env.get('PAYOUT_TEST_MODE') !== 'true') return json({ ok: false, error: 'payouts_not_configured' }, 503);

  const url = Deno.env.get('SUPABASE_URL')!;
  const admin = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const body = await req.json().catch(() => null);

  if (body?.action === 'penny_drop') {
    const userClient = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, {
      global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
    });
    const { data: auth } = await userClient.auth.getUser();
    if (!auth.user) return json({ ok: false, error: 'not_authenticated' }, 401);
    const { data: m, error } = await admin.from('payout_methods').select('upi_id, upi_verified_at').eq('user_id', auth.user.id).maybeSingle();
    if (error) return json({ ok: false, error: 'failed' }, 500);
    if (!m?.upi_id) return json({ ok: false, error: 'no_pending_upi' }, 400);
    if (m.upi_verified_at) return json({ ok: true, verified: true });
    const verified = !m.upi_id.toLowerCase().startsWith('fail');
    const { error: e2 } = await admin.rpc('hustle_confirm_penny_drop', {
      p_user: auth.user.id, p_upi: m.upi_id, p_ok: verified, p_ref: `test-${crypto.randomUUID()}`,
    });
    if (e2) return json({ ok: false, error: 'failed' }, 500);
    return json({ ok: true, verified });
  }

  if (body?.action === 'simulate') {
    const secret = Deno.env.get('PAYOUT_SIM_SECRET');
    if (!secret || req.headers.get('x-payout-secret') !== secret) return json({ ok: false, error: 'forbidden' }, 403);
    if (body.withdrawalId) {
      if (body.status !== 'paid' && body.status !== 'returned') return json({ ok: false, error: 'invalid_status' }, 400);
      const { error } = await admin.rpc('hustle_payout_set_status', {
        p_withdrawal: body.withdrawalId, p_status: body.status, p_provider_ref: `test-${crypto.randomUUID()}`,
      });
      return error ? json({ ok: false, error: error.message }, 400) : json({ ok: true });
    }
    const { data: queue, error } = await admin.rpc('hustle_payout_queue');
    if (error) return json({ ok: false, error: 'failed' }, 500);
    let sent = 0;
    for (const w of (queue ?? []) as { withdrawal_id: string }[]) {
      const { error: e2 } = await admin.rpc('hustle_payout_mark_sent', { p_withdrawal: w.withdrawal_id, p_provider_ref: `test-${crypto.randomUUID()}` });
      if (!e2) sent++;
    }
    return json({ ok: true, sent });
  }

  return json({ ok: false, error: 'unknown_action' }, 400);
});
