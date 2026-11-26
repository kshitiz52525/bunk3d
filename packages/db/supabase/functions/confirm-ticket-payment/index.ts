// Confirms a ticket payment. The signed-in student calls it with the payment the database opened for them
// (poppin_create_order); only this function, with the service role, can mark a payment as paid.
//
// There are no Razorpay keys yet. With the secret PAYMENT_TEST_MODE=true (staging only) it SIMULATES a successful
// payment: no money moves and the reference starts with "pay_test_". Without that secret it refuses.
// Production must never set PAYMENT_TEST_MODE. When Razorpay is added, replace the simulation with signature
// verification of Razorpay's response (and its webhook), and pass the captured amount from Razorpay.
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

  if (Deno.env.get('PAYMENT_TEST_MODE') !== 'true') return json({ ok: false, error: 'payments_not_configured' }, 503);

  const body = await req.json().catch(() => null);
  const paymentId = String(body?.paymentId ?? '');
  if (!/^[0-9a-f-]{36}$/i.test(paymentId)) return json({ ok: false, error: 'invalid_payment' }, 400);

  const admin = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  // The amount comes from the database row, never from the caller. RLS lets the student read only their own payment.
  const { data: pay } = await userClient.from('ticket_payments').select('total_paise').eq('id', paymentId).maybeSingle();
  if (!pay) return json({ ok: false, error: 'invalid_payment' }, 404);

  const { data, error } = await admin.rpc('poppin_confirm_payment', {
    p_payment: paymentId,
    p_user: auth.user.id,
    p_provider_ref: `pay_test_${paymentId.replace(/-/g, '')}`,
    p_amount_paise: pay.total_paise,
  });
  if (error) return json({ ok: false, error: 'failed' }, 500);
  return json({ ok: true, result: data });
});
