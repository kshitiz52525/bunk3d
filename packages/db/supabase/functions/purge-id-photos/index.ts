// Deletes student ID photos 30 days after review. Run on a schedule (daily). Not callable by students:
// the caller must send the CRON_SECRET header. Deleting the file and clearing the path are one step each,
// and a photo is only marked purged after the file is really gone.
import { createClient } from 'npm:@supabase/supabase-js@2';

Deno.serve(async (req) => {
  const secret = Deno.env.get('CRON_SECRET');
  if (!secret || req.headers.get('x-cron-secret') !== secret) {
    return new Response(JSON.stringify({ ok: false, error: 'forbidden' }), { status: 403 });
  }
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data: due, error } = await admin.rpc('id_photos_due_for_purge');
  if (error) return new Response(JSON.stringify({ ok: false, error: 'query_failed' }), { status: 500 });

  let purged = 0;
  const failed: string[] = [];
  for (const row of (due ?? []) as { verification_id: string; path: string }[]) {
    const { error: rmErr } = await admin.storage.from('id-photos').remove([row.path]);
    if (rmErr) { failed.push(row.verification_id); continue; }
    const { error: markErr } = await admin.rpc('mark_id_photo_purged', { p_verification: row.verification_id });
    if (markErr) failed.push(row.verification_id); else purged++;
  }
  return new Response(JSON.stringify({ ok: failed.length === 0, purged, failed }), { status: failed.length ? 207 : 200 });
});
