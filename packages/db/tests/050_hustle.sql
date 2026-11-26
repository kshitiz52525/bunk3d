-- The Hustle: gigs, apply, work, review, disputes, earnings, escrow and ledger, payouts, TDS, Swap, portfolio, RLS.
-- t.raises: the call must fail with exactly this error code string (database functions raise short codes).
create function t.raises(p_name text, p_sql text, p_code text) returns void language plpgsql as $f$
declare m text;
begin
  begin
    execute p_sql;
  exception when others then
    get stacked diagnostics m = message_text;
    insert into t.results values (p_name || case when m = p_code then '' else ' (got ' || m || ')' end, m = p_code);
    return;
  end;
  insert into t.results values (p_name || ' (expected ' || p_code || ', got none)', false);
end $f$;
grant execute on function t.raises(text, text, text) to public;

do $$
declare
  c1 uuid := 'e5000000-0000-0000-0000-0000000000c1'; -- wave 3
  c2 uuid := 'e5000000-0000-0000-0000-0000000000c2'; -- wave 3, another campus
  c0 uuid := 'e5000000-0000-0000-0000-0000000000c0'; -- wave 2
  u1 uuid := 'e5000000-0000-0000-0000-000000000001';
  u2 uuid := 'e5000000-0000-0000-0000-000000000002';
  u3 uuid := 'e5000000-0000-0000-0000-000000000003'; -- other campus
  u4 uuid := 'e5000000-0000-0000-0000-000000000004'; -- wave 2
  u5 uuid := 'e5000000-0000-0000-0000-000000000005'; -- unverified
  ld uuid := 'e5000000-0000-0000-0000-000000000006'; -- student club lead
  bs uuid := 'e5000000-0000-0000-0000-0000000000b1'; -- brand staff
  bx uuid := 'e5000000-0000-0000-0000-0000000000b2'; -- another brand's staff
  ops uuid := 'e5000000-0000-0000-0000-0000000000a1';
  fin uuid := 'e5000000-0000-0000-0000-0000000000a2';
  br uuid := 'e5000000-0000-0000-0000-0000000000d1';
  br2 uuid := 'e5000000-0000-0000-0000-0000000000d2';
  cl uuid := 'e5000000-0000-0000-0000-0000000000f1';
  g1 uuid := 'e5000000-0000-0000-0000-000000000101'; -- brand paid 1,200
  g2 uuid := 'e5000000-0000-0000-0000-000000000102'; -- club 800
  g3 uuid := 'e5000000-0000-0000-0000-000000000103'; -- other campus only
  g4 uuid := 'e5000000-0000-0000-0000-000000000104'; -- 1 slot
  g5 uuid := 'e5000000-0000-0000-0000-000000000105'; -- draft
  g6 uuid := 'e5000000-0000-0000-0000-000000000106'; -- 6,00,000 for TDS
  g7 uuid := 'e5000000-0000-0000-0000-000000000107'; -- rejected then disputed
  a1 uuid; a2 uuid; a4 uuid; a6 uuid; a7 uuid; a8 uuid; e1 uuid; e2 uuid; e6 uuid; w1 uuid; w2 uuid; lid uuid; did uuid;
  r jsonb; r2 jsonb; s text; n bigint; tbl text; ok_ boolean;
  files jsonb := '[{"name":"proof.zip","sizeLabel":"1 MB","path":"/etc/x"}]';
begin
  insert into public.campuses (id, slug, short, name, city, verify_method, status, wave) values
    (c1, 'e5-one', 'E5A', 'E5 One', 'Bengaluru', 'id', 'live', 3), (c2, 'e5-two', 'E5B', 'E5 Two', 'Bengaluru', 'id', 'live', 4),
    (c0, 'e5-zero', 'E5Z', 'E5 Zero', 'Bengaluru', 'id', 'live', 2);
  insert into auth.users (id, aud, role, email)
    select x, 'authenticated', 'authenticated', x::text || '@e5.test' from unnest(array[u1, u2, u3, u4, u5, ld]) x;
  insert into auth.users (id, aud, role, email, raw_app_meta_data)
    select x, 'authenticated', 'authenticated', x::text || '@e5.test', '{"staff":"true"}'::jsonb from unnest(array[bs, bx, ops, fin]) x;
  update public.users set campus_id = c1, verified_status = 'verified' where id in (u1, u2, ld);
  update public.users set campus_id = c2, verified_status = 'verified' where id = u3;
  update public.users set campus_id = c0, verified_status = 'verified' where id = u4;
  update public.users set campus_id = c1 where id = u5;
  insert into public.profiles (user_id, campus_id, name, username, degree, dept, year) values
    (u1, c1, 'Sana Kapoor', 'e5.sana', 'B.Des', 'Design', '2nd'), (u2, c1, 'Dev Rao', 'e5.dev', 'B.Tech', 'CSE', '1st'),
    (u3, c2, 'Tara Shah', 'e5.tara', 'B.Tech', 'ECE', '4th'), (ld, c1, 'Lead Person', 'e5.lead', 'B.Tech', 'CSE', '3rd');
  insert into public.brands (id, name, short, label, verified) values (br, 'E5 Sample Brand', 'E5B', 'brand', true), (br2, 'E5 Other Brand', 'E5O', 'brand', true);
  insert into public.clubs (id, campus_id, slug, short, name, category) values (cl, c1, 'e5-club', 'E5C', 'E5 Club', 'Tech');
  insert into public.club_members (club_id, user_id, role) values (cl, ld, 'lead'), (cl, u2, 'member');
  insert into public.staff_members (user_id, name, role, brand_id) values (bs, 'Brand Staff', 'brand_owner', br), (bx, 'Other Staff', 'brand_owner', br2);
  insert into public.staff_members (user_id, name, role) values (ops, 'Ops', 'ops'), (fin, 'Fin', 'finance');

  insert into public.gigs (id, brand_id, club_id, payer_name, payer_short, payer_label, cat, title, pay_paise, kind, slots_total, milestones, reviewer_name, reviewer_role, deliverables, status)
  select v.id, case when v.club then null else br end, case when v.club then cl end, 'E5 Payer', 'E5', 'brand', 'campus', v.title, v.pay, v.kind, v.slots, array['One', 'Two'], 'Rev', 'lead', array['Do it'], v.status
  from (values (g1, false, 'E5 gig one', 120000::bigint, 'paid', null::int, 'open'), (g2, true, 'E5 club gig', 80000, 'club', null, 'open'),
               (g3, false, 'E5 other campus', 50000, 'paid', null, 'open'), (g4, false, 'E5 one slot', 100000, 'paid', 1, 'open'),
               (g5, false, 'E5 draft', 100000, 'paid', null, 'draft'), (g6, false, 'E5 big', 60000000, 'paid', null, 'open'),
               (g7, false, 'E5 disputed', 150000, 'paid', null, 'open')) v(id, club, title, pay, kind, slots, status);
  insert into public.gig_campuses select x, c1 from unnest(array[g1, g2, g4, g5, g6, g7]) x;
  insert into public.gig_campuses values (g3, c2), (g1, c0);

  select bool_and(c.relrowsecurity) into ok_ from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r';
  perform t.ok('every public table has RLS', ok_);

  -- ---------- wave gate ----------
  perform t.as_user(u4);
  perform t.raises('below wave 3: no gig list', 'select public.hustle_list_gigs()', 'wave_locked');
  perform t.raises('below wave 3: cannot apply', format('select public.hustle_apply(%L, ''x'', ''{}'', ''yes'', true)', g1), 'wave_locked');
  perform t.raises('below wave 3: no bag', 'select public.hustle_get_bag()', 'wave_locked');
  perform t.raises('below wave 3: no swap', 'select public.hustle_list_listings()', 'wave_locked');
  perform t.raises('below wave 3: cannot list', 'select public.hustle_create_listing(''Chair'', 100, false, ''Good'', ''Hostel'', '''', 0)', 'wave_locked');
  perform t.raises('below wave 3: no payout setup', 'select public.hustle_verify_pan(''ABCDE1234F'')', 'wave_locked');
  perform t.raises('below wave 3: no portfolio', 'select public.hustle_get_portfolio()', 'wave_locked');
  perform t.ok('below wave 3: gig rows are invisible even when targeted at the campus', (select count(*) from public.gigs where id = g1) = 0 and (select count(*) from public.brands) = 0);
  perform t.ok('below wave 3: fee calculator still works', (public.hustle_calculate_take_home(250000, 'paid', 500000) ->> 'takeHomePaise') = '235250');

  -- ---------- gig visibility and cards ----------
  perform t.as_user(u1);
  r := public.hustle_list_gigs('for-you');
  perform t.ok('lists open gigs for own campus only', (select array_agg(x ->> 'id' order by x ->> 'id') from jsonb_array_elements(r) x where x ->> 'id' like 'e5%') = array[g1, g2, g4, g6, g7]::text[]);
  perform t.ok('table read matches: no draft, no other campus', (select count(*) from public.gigs where id in (g1, g3, g5)) = 1);
  select x into r2 from jsonb_array_elements(r) x where x ->> 'id' = g1::text;
  perform t.ok('card shows 1,200 first gig take-home as separate lines', r2 -> 'takeHome' = '{"payPaise":120000,"feeRateBp":500,"waivedPaise":100000,"feePaise":1000,"gstPaise":180,"takeHomePaise":118820}'::jsonb);
  perform t.raises('another campus gig is not found', format('select public.hustle_get_gig(%L)', g3), 'not_found');
  perform t.raises('draft gig is not found', format('select public.hustle_get_gig(%L)', g5), 'not_found');
  perform t.ok('reply days are null with no history', public.hustle_get_gig(g1) -> 'replyDays' is null and public.hustle_preview_application(g1) -> 'replyDays' = 'null'::jsonb);
  perform t.ok('save toggles on and off', public.hustle_toggle_save_gig(g1) and not public.hustle_toggle_save_gig(g1));
  perform public.hustle_toggle_save_gig(g2);
  perform t.as_user(u2);
  perform t.ok('saved gigs are private', (select count(*) from public.saved_gigs) = 0);

  -- ---------- apply ----------
  perform t.as_user(u5);
  perform t.raises('unverified students cannot apply', format('select public.hustle_apply(%L, ''x'', ''{}'', ''yes'', true)', g1), 'verify_required');
  perform t.as_user(u1);
  perform t.raises('scope and pay must be accepted', format('select public.hustle_apply(%L, ''x'', ''{}'', ''yes'', false)', g1), 'scope_not_accepted');
  perform t.raises('cannot attach work that is not yours', format('select public.hustle_apply(%L, ''x'', ''{nope}'', ''yes'', true)', g1), 'not_found');
  r := public.hustle_apply(g1, 'I can do it', '{}', 'yes', true);
  a1 := (r ->> 'id')::uuid;
  perform t.ok('apply locks the fee and costs nothing', r -> 'lockedTakeHome' ->> 'takeHomePaise' = '118820' and r ->> 'costToApplyPaise' = '0' and r ->> 'scopeAcceptedAtMs' is not null);
  perform t.ok('applying posts no money', (select count(*) from public.ledger_entries) = 0);
  perform t.raises('one application per gig', format('select public.hustle_apply(%L, ''x'', ''{}'', ''yes'', true)', g1), 'already_applied');
  perform t.raises('no workspace before being picked', format('select public.hustle_get_workspace(%L)', a1), 'not_in_state');
  perform t.raises('no proof before being picked', format('select public.hustle_submit_proof(%L, '''', %L)', a1, files), 'not_in_state');
  perform t.denied('student cannot select themself', format('select public.hustle_publisher_set_application(%L, ''selected'')', a1), '42501');
  perform t.denied('student cannot change the locked amount', format('update public.applications set pay_paise = 999999, take_home_paise = 999999 where id = %L', a1), '42501');
  a4 := (public.hustle_apply(g4, '', '{}', 'yes', true) ->> 'id')::uuid;
  a7 := (public.hustle_apply(g7, '', '{}', 'part', true) ->> 'id')::uuid;
  a6 := (public.hustle_apply(g2, '', '{}', 'yes', true) ->> 'id')::uuid;

  perform t.as_user(u2);
  perform t.ok('others cannot read my application', (select count(*) from public.applications) = 0 and (select count(*) from public.work_milestones) = 0);
  perform t.raises('others cannot open my work', format('select public.hustle_get_proof(%L)', a1), 'not_found');
  a8 := (public.hustle_apply(g4, '', '{}', 'yes', true) ->> 'id')::uuid;
  perform t.as_user(u3);
  perform t.raises('cannot apply to another campus gig', format('select public.hustle_apply(%L, '''', ''{}'', ''yes'', true)', g1), 'not_found');
  perform t.as_user(ld);
  perform t.raises('a publisher cannot apply to their own gig', format('select public.hustle_apply(%L, '''', ''{}'', ''yes'', true)', g2), 'not_found');

  -- ---------- publisher ----------
  perform t.as_user(bx);
  perform t.denied('another brand cannot see applicants', format('select public.hustle_publisher_applications(%L)', g1), '42501');
  perform t.denied('another brand cannot select', format('select public.hustle_publisher_set_application(%L, ''selected'')', a1), '42501');
  perform t.ok('another brand cannot read applications', (select count(*) from public.applications) = 0);
  perform t.as_user(u2);
  perform t.denied('a plain club member is not a reviewer', format('select public.hustle_publisher_set_application(%L, ''selected'')', a6), '42501');
  perform t.as_user(bs);
  perform t.ok('brand staff see their applicants by name', public.hustle_publisher_applications(g1) -> 0 ->> 'name' = 'Sana Kapoor');
  perform t.ok('brand staff read their own applications only', (select count(*) from public.applications where id in (a1, a6)) = 1);
  perform public.hustle_publisher_set_application(a1, 'selected');
  perform public.hustle_publisher_set_application(a4, 'selected');
  perform t.raises('no more picks than slots', format('select public.hustle_publisher_set_application(%L, ''selected'')', a8), 'gig_full');
  perform public.hustle_publisher_set_application(a7, 'selected');
  perform t.as_user(ld);
  perform public.hustle_publisher_set_application(a6, 'selected');
  perform t.as_user(u3);
  perform t.ok('nothing of gig one leaks to other students', (select count(*) from public.applications) = 0);
  perform t.as_user(ld);
  perform t.raises('slot-full gig refuses new applications', format('select public.hustle_apply(%L, '''', ''{}'', ''yes'', true)', g4), 'gig_full');

  -- ---------- workspace, proof, review ----------
  perform t.as_user(u1);
  r := public.hustle_get_workspace(a1);
  perform t.ok('workspace opens with milestones', jsonb_array_length(r -> 'milestones') = 2 and r ->> 'status' = 'in_progress');
  perform t.raises('every milestone first', format('select public.hustle_submit_proof(%L, '''', %L)', a1, files), 'milestones_incomplete');
  perform public.hustle_toggle_milestone(a1, 0);
  perform public.hustle_toggle_milestone(a1, 1);
  perform t.raises('a file is required', format('select public.hustle_submit_proof(%L, '''', ''[]'')', a1), 'proof_files_required');
  perform public.hustle_save_proof_draft(a1, 'draft', files);
  r := public.hustle_submit_proof(a1, 'done', files);
  perform t.ok('3 day review clock starts', r ->> 'status' = 'in_review' and (r ->> 'reviewDeadlineAtMs')::bigint - (r ->> 'submittedAtMs')::bigint = 259200000);
  perform t.ok('file entries keep only name and size', r -> 'files' -> 0 = '{"name":"proof.zip","sizeLabel":"1 MB"}'::jsonb);
  perform t.denied('a student cannot approve their own work', format('select public.hustle_publisher_review(%L, ''approve'')', a1), '42501');
  perform t.denied('a student cannot write a review', format('insert into public.reviews (application_id, action) values (%L, ''approve'')', a1), '42501');
  perform t.denied('a student cannot flip their own status', format('update public.applications set status = ''approved'' where id = %L', a1), '42501');
  perform t.as_user(bs);
  perform t.raises('changes need a reason', format('select public.hustle_publisher_review(%L, ''changes'', '' '')', a1), 'reason_required');
  perform public.hustle_publisher_review(a1, 'changes', 'fix 1');
  perform t.as_user(u1);
  perform public.hustle_submit_proof(a1, 'v2', files);
  perform t.as_user(bs);
  perform public.hustle_publisher_review(a1, 'changes', 'fix 2');
  perform t.as_user(u1);
  r := public.hustle_submit_proof(a1, 'v3', files);
  perform t.ok('two revisions used', r ->> 'revisionsUsed' = '2');
  perform t.as_user(bs);
  perform t.raises('no third revision', format('select public.hustle_publisher_review(%L, ''changes'', ''fix 3'')', a1), 'no_revisions_left');
  perform t.as_admin();
  update public.applications set submitted_at = now() - interval '2 days 23 hours' where id = a1;
  perform t.as_user(u1);
  perform t.ok('still in review before 3 days', public.hustle_get_proof(a1) ->> 'status' = 'in_review');
  perform t.as_admin();
  update public.applications set submitted_at = now() - interval '3 days 1 minute' where id = a1;
  perform t.as_user(bs);
  perform t.raises('the publisher cannot reject after the 3 days', format('select public.hustle_publisher_review(%L, ''reject'', ''late'')', a1), 'not_in_state');
  perform t.as_user(u1);
  r := public.hustle_get_proof(a1);
  e1 := (r ->> 'earningId')::uuid;
  perform t.ok('silence for 3 days auto-approves', r ->> 'status' = 'approved' and (r ->> 'autoApproved')::boolean and e1 is not null);
  r := public.hustle_get_earning(e1);
  perform t.ok('earning is Pending with the locked fee', r ->> 'stage' = 'pending' and r ->> 'grossPaise' = '120000' and r ->> 'feePaise' = '1000' and r ->> 'gstPaise' = '180' and r ->> 'netPaise' = '118820');
  perform t.ok('six steps, only reached ones dated', jsonb_array_length(r -> 'steps') = 6 and r -> 'steps' -> 1 ->> 'atMs' is not null and r -> 'steps' -> 2 -> 'atMs' = 'null'::jsonb);
  perform t.as_admin();
  perform t.ok('lifetime earnings are the approved gross', private.lifetime_earned(u1) = 120000);
  perform t.ok('no money moves while Pending', (select count(*) from public.ledger_entries where owner_id in (u1::text, g1::text)) = 0);

  -- the fee on an earlier application stays locked even though lifetime earnings changed
  perform t.as_user(u1);
  r := public.hustle_get_workspace(a4);
  perform t.ok('fee stays locked at apply', r -> 'takeHome' ->> 'waivedPaise' = '100000' and r -> 'takeHome' ->> 'feePaise' = '0');
  perform t.denied('a student cannot mark an earning payable', format('update public.earnings set stage = ''payable'' where id = %L', e1), '42501');
  perform t.denied('a student cannot fund escrow', format('select public.hustle_fund_escrow(%L, 120000)', g1), '42501');

  -- ---------- hold, escrow, ledger ----------
  perform t.as_admin();
  update public.earnings set pending_at = now() - interval '8 days', hold_ends_at = now() - interval '1 day' where id = e1;
  perform t.as_user(u1);
  perform t.ok('after 7 days it is Approved, waiting for escrow', public.hustle_get_earning(e1) ->> 'stage' = 'approved');
  perform t.as_service();
  perform public.hustle_fund_escrow(g1, 100000);
  perform t.as_user(u1);
  perform t.ok('under-funded escrow releases nothing', public.hustle_get_earning(e1) ->> 'stage' = 'approved');
  perform t.as_service();
  perform public.hustle_fund_escrow(g1, 20000);
  perform t.ok('the scheduled tick releases it', public.hustle_earnings_tick() >= 1);
  perform t.as_admin();
  perform t.ok('now Payable', (select stage from public.earnings where id = e1) = 'payable');
  perform t.ok('escrow is emptied', private.escrow_balance(g1) = 0);
  perform t.ok('student is owed the take-home', (select sum(credit_paise - debit_paise) from public.ledger_entries where account = 'student_payable' and owner_id = u1::text) = 118820);
  perform t.ok('fee and GST posted', (select sum(credit_paise) from public.ledger_entries where account = 'fee_revenue' and owner_id = u1::text) = 1000
    and (select sum(credit_paise) from public.ledger_entries where account = 'gst_payable' and owner_id = u1::text) = 180);
  perform t.ok('every transaction balances', not exists (select 1 from public.ledger_entries group by txn_id having sum(debit_paise) <> sum(credit_paise)));
  perform t.ok('one GST invoice for the fee', (select count(*) = 1 and sum(total_paise) = 1180 from public.gst_invoices where student_id = u1 and kind = 'student_fee'));
  perform t.denied('ledger cannot be edited', 'update public.ledger_entries set memo = ''x''', '42501');
  perform t.denied('ledger cannot be deleted', 'delete from public.ledger_entries', '42501');
  perform t.denied('invoices cannot be edited', 'update public.gst_invoices set taxable_paise = 1', '42501');
  perform t.raises('an unbalanced transaction is refused', 'select private.post_txn(''bad'', ''[{"a":"bank","d":10},{"a":"escrow","c":9}]'')', 'ledger_unbalanced');
  perform t.raises('a one-line transaction is refused', 'select private.post_txn(''bad'', ''[{"a":"bank","d":10}]'')', 'ledger_unbalanced');

  perform t.as_user(u1);
  perform t.ok('students cannot read the ledger', (select count(*) from public.ledger_entries) = 0);
  perform t.ok('students read their own invoice and TDS rows', (select count(*) from public.gst_invoices) = 1 and (select count(*) from public.tds_entries) = 1);
  perform t.as_user(fin);
  perform t.ok('finance reads the ledger', (select count(*) from public.ledger_entries where owner_id = g1::text) = 3);
  perform t.denied('finance cannot write the ledger directly', 'insert into public.ledger_entries (txn_id, memo, account, debit_paise) values (gen_random_uuid(), ''x'', ''bank'', 1)', '42501');
  perform t.as_user(u2);
  perform t.ok('others cannot read my earnings or invoices', (select count(*) from public.earnings) + (select count(*) from public.gst_invoices) + (select count(*) from public.tds_entries) = 0);
  perform t.raises('others cannot open my earning', format('select public.hustle_get_earning(%L)', e1), 'not_found');
  perform t.as_user(bs);
  perform t.ok('the publisher cannot read student earnings', (select count(*) from public.earnings) = 0);

  -- ---------- payout setup ----------
  perform t.as_user(u5);
  perform t.raises('payout setup needs verification', 'select public.hustle_verify_pan(''ABCDE1234F'')', 'verify_required');
  perform t.as_user(u1);
  perform t.raises('withdraw needs setup', 'select public.hustle_withdraw(10000, ''standard'', ''e5-key-000'')', 'payout_setup_required');
  perform t.raises('UPI needs PAN first', 'select public.hustle_start_upi(''sana@okaxis'')', 'payout_setup_required');
  perform t.raises('consent needs UPI first', 'select public.hustle_agree_payout_consent()', 'payout_setup_required');
  perform t.raises('bad PAN', 'select public.hustle_verify_pan(''nope'')', 'invalid_pan');
  r := public.hustle_verify_pan('abcde1234f');
  perform t.ok('PAN comes back masked only', r -> 'steps' -> 0 ->> 'summary' = 'ABCDE••••F · name check pending' and r::text !~ '1234');
  perform t.denied('no client can read the PAN vault', 'select * from private.pan_vault', '42501');
  perform t.denied('no client can read vault secrets', 'select * from vault.decrypted_secrets', '42501');
  perform t.denied('students cannot call the PAN reader', format('select public.hustle_payout_pan(%L)', u1), '42501');
  perform t.ok('the payout row holds only the mask', (select to_jsonb(m)::text !~ '1234' from public.payout_methods m));
  perform t.raises('bad UPI', 'select public.hustle_start_upi(''sana'')', 'invalid_upi');
  r := public.hustle_start_upi('sana@okaxis');
  perform t.ok('UPI is not done until the penny drop is confirmed', r ->> 'next' = 'upi' and r -> 'upiId' = 'null'::jsonb);
  perform t.denied('a student cannot confirm their own penny drop', format('select public.hustle_confirm_penny_drop(%L, ''sana@okaxis'', true, ''x'')', u1), '42501');
  perform t.denied('a student cannot write payout details', 'update public.payout_methods set upi_verified_at = now()', '42501');
  perform t.as_service();
  perform public.hustle_confirm_penny_drop(u1, 'sana@okaxis', true, 'e5-penny');
  perform t.ok('the server can read the PAN for filing', public.hustle_payout_pan(u1) = 'ABCDE1234F');
  perform t.as_admin();
  perform t.ok('PAN is stored encrypted', (select position(convert_to('ABCDE1234F', 'utf8') in pan_enc) = 0 from private.pan_vault where user_id = u1));
  perform t.ok('PAN reads are audited', exists (select 1 from public.audit_log where action = 'payout.pan.read' and target_id = u1::text));
  perform t.as_user(u1);
  r := public.hustle_agree_payout_consent();
  perform t.ok('setup completes in order', (r ->> 'complete')::boolean and r ->> 'doneCount' = '3' and r ->> 'upiId' = 'sana@okaxis');
  perform t.as_user(u2);
  perform t.ok('nobody else sees my payout details', (select count(*) from public.payout_methods) = 0);

  -- ---------- withdrawals ----------
  perform t.as_user(u1);
  perform t.ok('quote: instant costs 15', public.hustle_quote_withdrawal(50000, 'instant') @> '{"feePaise":1500,"receivePaise":48500,"ok":true}');
  perform t.ok('quote: standard is free', public.hustle_quote_withdrawal(50000, 'standard') @> '{"feePaise":0,"receivePaise":50000,"ok":true}');
  perform t.raises('minimum 100', 'select public.hustle_withdraw(5000, ''standard'', ''e5-key-001'')', 'below_minimum');
  perform t.raises('never above payable', 'select public.hustle_withdraw(118821, ''standard'', ''e5-key-002'')', 'above_payable');
  perform t.raises('negative amounts are refused', 'select public.hustle_withdraw(-50000, ''standard'', ''e5-key-002'')', 'below_minimum');
  perform t.raises('a key is required', 'select public.hustle_withdraw(50000, ''standard'', null)', 'not_in_state');
  r := public.hustle_withdraw(50000, 'instant', 'e5-key-100');
  w1 := (r ->> 'id')::uuid;
  perform t.ok('instant withdrawal is processing', r ->> 'status' = 'processing' and r ->> 'feePaise' = '1500' and r ->> 'receivePaise' = '48500');
  r2 := public.hustle_withdraw(50000, 'instant', 'e5-key-100');
  perform t.ok('same key returns the same withdrawal', r2 ->> 'id' = r ->> 'id' and (select count(*) from public.withdrawals) = 1);
  perform t.raises('same key with another amount is refused', 'select public.hustle_withdraw(60000, ''instant'', ''e5-key-100'')', 'not_in_state');
  r := public.hustle_get_bag();
  perform t.ok('bag: payable reduced, processing shown', r ->> 'payablePaise' = '68820' and r -> 'states' -> 3 ->> 'paise' = '50000');
  perform t.denied('a student cannot mark themself paid', format('select public.hustle_payout_set_status(%L, ''paid'')', w1), '42501');
  perform t.denied('a student cannot edit a withdrawal', format('update public.withdrawals set status = ''paid'' where id = %L', w1), '42501');
  perform t.denied('a student cannot mark a payout sent', format('select public.hustle_payout_mark_sent(%L, ''x'')', w1), '42501');
  w2 := (public.hustle_withdraw(68820, 'standard', 'e5-key-200') ->> 'id')::uuid;
  perform t.ok('fully allocated earning is Processing', public.hustle_get_earning(e1) ->> 'stage' = 'processing');
  perform t.as_user(u2);
  perform t.raises('others cannot see my withdrawal', format('select public.hustle_get_withdrawal(%L)', w1), 'not_found');
  perform t.ok('others see no withdrawal rows', (select count(*) from public.withdrawals) + (select count(*) from public.withdrawal_allocations) = 0);
  perform t.as_service();
  perform t.ok('queue lists unsent payouts', (select count(*) from public.hustle_payout_queue() where student_id = u1) = 2);
  perform public.hustle_payout_mark_sent(w2, 'e5-ref-2');
  perform public.hustle_payout_set_status(w2, 'returned', null, null);
  perform t.as_user(u1);
  perform t.ok('a bounced payout returns the money', public.hustle_get_bag() ->> 'payablePaise' = '68820' and public.hustle_get_earning(e1) ->> 'stage' = 'payable');
  perform t.ok('the return is explained', public.hustle_get_withdrawal(w2) ->> 'status' = 'returned' and public.hustle_get_withdrawal(w2) ->> 'note' is not null);
  perform t.as_service();
  perform public.hustle_payout_set_status(w1, 'paid', 'e5-ref-1');
  perform public.hustle_payout_set_status(w1, 'paid', 'e5-ref-1');
  perform t.raises('a paid payout cannot bounce back', format('select public.hustle_payout_set_status(%L, ''returned'')', w1), 'not_in_state');
  perform t.as_admin();
  perform t.ok('paid once: instant fee 12.71 + 2.29 GST', (select sum(credit_paise) from public.ledger_entries where account = 'instant_fee' and owner_id = u1::text) = 1271
    and (select count(*) = 1 and sum(total_paise) = 1500 from public.gst_invoices where student_id = u1 and kind = 'instant_fee'));
  perform t.ok('ledger matches the bank', (select sum(debit_paise) from public.ledger_entries where account = 'student_payable' and owner_id = u1::text) = 50000);
  perform t.as_user(u1);
  w2 := (public.hustle_withdraw(68820, 'standard', 'e5-key-300') ->> 'id')::uuid;
  perform t.as_service();
  perform public.hustle_payout_set_status(w2, 'paid', 'e5-ref-3');
  perform t.as_user(u1);
  perform t.ok('earning and work end as Paid', public.hustle_get_earning(e1) ->> 'stage' = 'paid' and public.hustle_list_work('done') -> 0 ->> 'status' = 'paid');
  r := public.hustle_get_bag();
  perform t.ok('paid this year counts the landed withdrawals', r ->> 'paidThisFyPaise' = '118820' and r ->> 'payablePaise' = '0');
  perform t.ok('history has earnings and withdrawals', jsonb_array_length(public.hustle_list_history('all')) = 4 and jsonb_array_length(public.hustle_list_history('earnings')) = 1
    and (public.hustle_list_history('withdrawals') -> 0 ->> 'amountPaise')::bigint < 0);
  perform t.as_admin();
  perform t.ok('student_payable nets to zero', (select sum(credit_paise - debit_paise) from public.ledger_entries where account = 'student_payable' and owner_id = u1::text) = 0);

  -- ---------- reject, dispute, Ops ----------
  perform t.as_user(u1);
  perform public.hustle_toggle_milestone(a7, 0); perform public.hustle_toggle_milestone(a7, 1);
  perform t.raises('no dispute before a rejection', format('select public.hustle_open_dispute(%L)', a7), 'cannot_open_dispute');
  perform public.hustle_submit_proof(a7, 'done', files);
  perform t.as_user(bs);
  perform public.hustle_publisher_review(a7, 'reject', 'Ran short.');
  perform t.as_service();
  perform public.hustle_fund_escrow(g7, 150000);
  perform t.as_user(u1);
  perform t.ok('can open after rejection', (public.hustle_get_dispute(a7) ->> 'canOpen')::boolean);
  r := public.hustle_open_dispute(a7);
  did := (r ->> 'id')::uuid;
  perform t.ok('48h window, escrow, no fee', (r ->> 'evidenceDeadlineAtMs')::bigint - (r ->> 'openedAtMs')::bigint = 172800000 and (r ->> 'inEscrow')::boolean and r ->> 'feeChargedPaise' = '0');
  perform t.ok('disputed money shows in the bag', public.hustle_get_bag() ->> 'disputedPaise' = '150000');
  perform t.denied('a student cannot decide their dispute', format('select public.hustle_ops_decide_dispute(%L, 150000, ''me'')', did), '42501');
  perform t.denied('a student cannot edit a dispute', format('update public.disputes set awarded_paise = 150000 where id = %L', did), '42501');
  perform t.as_user(bs);
  perform t.denied('the publisher cannot decide a dispute', format('select public.hustle_ops_decide_dispute(%L, 0, ''x'')', did), '42501');
  perform t.as_user(ops);
  perform t.raises('Ops waits for the evidence window', format('select public.hustle_ops_decide_dispute(%L, 150000, ''ok'')', did), 'evidence_window_open');
  perform t.as_user(u1);
  r := public.hustle_add_dispute_evidence(a7, 'I was there.', array['checkin.jpg']);
  perform t.ok('evidence received', r ->> 'status' = 'evidence_received' and not (r ->> 'canAddEvidence')::boolean);
  perform t.raises('evidence only once', format('select public.hustle_add_dispute_evidence(%L, ''again'', ''{}'')', a7), 'evidence_window_closed');
  perform t.as_user(ops);
  perform t.raises('Ops cannot award more than was disputed', format('select public.hustle_ops_decide_dispute(%L, 150001, ''x'')', did), 'invalid_amount');
  perform public.hustle_ops_decide_dispute(did, 150000, 'Photos show a full shift.');
  perform t.as_user(u1);
  r := public.hustle_get_dispute(a7) -> 'dispute';
  perform t.ok('dispute decided', r ->> 'status' = 'decided');
  r := public.hustle_get_earning((public.hustle_get_proof(a7) ->> 'earningId')::uuid);
  perform t.ok('no fee on disputed money', r ->> 'feePaise' = '0' and r ->> 'gstPaise' = '0' and r ->> 'netPaise' = '150000' and r ->> 'stage' = 'pending');

  -- late evidence
  perform public.hustle_toggle_milestone(a4, 0); perform public.hustle_toggle_milestone(a4, 1);
  perform public.hustle_submit_proof(a4, 'done', files);
  perform t.as_user(bs);
  perform public.hustle_publisher_review(a4, 'reject', 'No.');
  perform t.as_user(u1);
  perform public.hustle_open_dispute(a4);
  perform t.as_admin();
  update public.disputes set opened_at = now() - interval '49 hours' where application_id = a4;
  perform t.as_user(u1);
  perform t.raises('evidence closes after 48h', format('select public.hustle_add_dispute_evidence(%L, ''late'', ''{}'')', a4), 'evidence_window_closed');

  -- ---------- publisher approval, club fee, reversal ----------
  perform t.as_user(u1);
  perform public.hustle_toggle_milestone(a6, 0); perform public.hustle_toggle_milestone(a6, 1);
  perform public.hustle_submit_proof(a6, 'done', files);
  perform t.as_user(bs);
  perform t.denied('a brand cannot review a club gig', format('select public.hustle_publisher_review(%L, ''approve'')', a6), '42501');
  perform t.as_user(ld);
  perform public.hustle_publisher_review(a6, 'approve');
  perform t.as_admin();
  select id into e2 from public.earnings where application_id = a6;
  update public.earnings set pending_at = now() - interval '8 days', hold_ends_at = now() - interval '1 day' where id = e2;
  insert into public.ledger_entries (txn_id, memo, account, owner_id, debit_paise, credit_paise)
    select x.t, 'e5 club income', v.a, v.o, v.d, v.c from (select gen_random_uuid() as t) x,
    (values ('bank', null::text, 80000, 0), ('club_balance', cl::text, 0, 80000)) v(a, o, d, c);
  perform t.as_service();
  perform t.raises('a club cannot fund more than its balance', format('select public.hustle_fund_escrow(%L, 80001, ''club'')', g2), 'insufficient_balance');
  perform public.hustle_fund_escrow(g2, 80000, 'club');
  perform t.as_user(u1);
  r := public.hustle_get_earning(e2);
  perform t.ok('club gig releases at the locked 2.5% terms', r ->> 'stage' = 'payable' and r ->> 'feeRateBp' = '250' and (r ->> 'netPaise')::bigint = 80000 - (r ->> 'feePaise')::bigint - (r ->> 'gstPaise')::bigint);
  perform t.denied('students cannot reverse a release', format('select public.hustle_reverse_release(%L, ''x'')', e2), '42501');
  perform t.as_service();
  perform public.hustle_reverse_release(e2, 'chargeback');
  perform t.as_admin();
  perform t.ok('reversal returns escrow and the fee', private.escrow_balance(g2) = 80000 and (select stage from public.earnings where id = e2) = 'approved'
    and coalesce((select sum(credit_paise - debit_paise) from public.ledger_entries where account = 'student_payable' and owner_id = u1::text), 0) = 0);

  -- ---------- TDS 194-O: 0.1% above 5,00,000 a year ----------
  perform t.as_user(u2);
  a6 := (public.hustle_apply(g6, '', '{}', 'yes', true) ->> 'id')::uuid;
  perform t.as_user(bs);
  perform public.hustle_publisher_set_application(a6, 'selected');
  perform t.as_user(u2);
  perform public.hustle_toggle_milestone(a6, 0); perform public.hustle_toggle_milestone(a6, 1);
  perform public.hustle_submit_proof(a6, 'done', files);
  perform t.as_user(bs);
  perform public.hustle_publisher_review(a6, 'approve');
  perform t.as_admin();
  select id into e6 from public.earnings where application_id = a6;
  perform t.ok('TDS only on the part above 5 lakh', (select tds_paise = 10000 and fee_paise = 100000 and net_paise = 60000000 - 100000 - 18000 - 10000 from public.earnings where id = e6));
  update public.earnings set pending_at = now() - interval '8 days', hold_ends_at = now() - interval '1 day' where id = e6;
  perform t.as_service();
  perform public.hustle_fund_escrow(g6, 60000000);
  perform t.as_user(u2);
  perform public.hustle_get_bag();
  r := public.hustle_get_tax_summary();
  perform t.ok('tax summary shows the TDS, no certificate yet', r ->> 'tdsDeductedPaise' = '10000' and not (r ->> 'certificateIssued')::boolean);
  perform t.as_service();
  perform public.hustle_mark_tds_certificate_issued(u2, r ->> 'fy');
  perform t.as_user(u2);
  perform t.ok('certificate shows once issued', (public.hustle_get_tax_summary() ->> 'certificateIssued')::boolean);
  perform t.as_admin();
  perform t.ok('TDS posted to tds_payable', (select sum(credit_paise) from public.ledger_entries where account = 'tds_payable' and owner_id = u2::text) = 10000);

  -- ---------- fees ----------
  perform t.as_user(u3);
  r := public.hustle_fee_calc_options();
  perform t.ok('calculator options', r -> 'levels' -> 1 ->> 'label' = '₹0 earned' and jsonb_array_length(r -> 'rules') = 8);
  perform t.ok('cap and flag', public.hustle_calculate_take_home(4000000, 'paid', 1000000) @> '{"feePaise":100000,"capped":true}');
  perform t.ok('3% after 25,000', public.hustle_calculate_take_home(100000, 'paid', 2500000) ->> 'feeRateBp' = '300');
  perform t.as_user(u2);
  perform t.ok('lifetime label uses Indian grouping', public.hustle_fee_calc_options() -> 'levels' -> 1 ->> 'label' = '₹6,00,000 earned');

  -- ---------- Swap ----------
  perform t.as_user(u1);
  r := public.hustle_create_listing('Casio calculator', 70000, true, 'Like new', 'Gear', 'Box and manual.', 1);
  lid := (r ->> 'id')::uuid;
  perform t.ok('lists under the real name', r ->> 'sellerName' = 'Sana K.' and r ->> 'sellerLine' = '2nd yr' and (r ->> 'mine')::boolean and not (r ->> 'seed')::boolean);
  perform t.raises('no weapons', 'select public.hustle_create_listing(''Air gun'', 100, false, ''Used'', ''Gear'', '''', 0)', 'banned_item');
  perform t.raises('no medicines', 'select public.hustle_create_listing(''Tablets strip'', 100, false, ''Used'', ''Gear'', ''medicine'', 0)', 'banned_item');
  perform t.raises('no leaked papers', 'select public.hustle_create_listing(''Leaked question paper'', 100, false, ''Used'', ''Books'', '''', 0)', 'banned_item');
  perform t.raises('no notes for exams', 'select public.hustle_create_listing(''Notes for the exam'', 100, false, ''Used'', ''Books'', '''', 0)', 'banned_item');
  perform t.raises('title needed', 'select public.hustle_create_listing('' a '', 100, false, ''Used'', ''Gear'', '''', 0)', 'invalid_listing');
  perform t.raises('no negative price', 'select public.hustle_create_listing(''Chair'', -1, false, ''Used'', ''Gear'', '''', 0)', 'invalid_listing');
  perform t.denied('no direct listing insert', format('insert into public.listings (campus_id, seller_id, title, price_paise, condition, category) values (%L, %L, ''Gun'', 1, ''Good'', ''Gear'')', c1, u1), '42501');
  perform t.as_user(u5);
  perform t.raises('unverified cannot list', 'select public.hustle_create_listing(''Chair'', 100, false, ''Used'', ''Hostel'', '''', 0)', 'verify_required');
  perform t.as_user(u2);
  perform t.ok('same campus sees it', exists (select 1 from jsonb_array_elements(public.hustle_list_listings('Gear')) x where x ->> 'id' = lid::text and not (x ->> 'mine')::boolean));
  perform t.raises('only the seller marks sold', format('select public.hustle_mark_listing_sold(%L)', lid), 'not_found');
  perform t.as_user(u3);
  perform t.ok('another campus never sees it', not exists (select 1 from jsonb_array_elements(public.hustle_list_listings()) x where x ->> 'id' = lid::text) and (select count(*) from public.listings where id = lid) = 0);
  perform t.raises('another campus cannot open it', format('select public.hustle_get_listing(%L)', lid), 'not_found');
  perform t.as_user(u4);
  perform t.ok('below wave 3 sees no listings', (select count(*) from public.listings) = 0);
  perform t.as_admin();
  insert into public.blocks values (u1, u2);
  perform t.as_user(u2);
  perform t.ok('blocked people do not see each other', (select count(*) from public.listings where id = lid) = 0);
  perform t.raises('blocked cannot open it', format('select public.hustle_get_listing(%L)', lid), 'not_found');
  perform t.as_user(u1);
  perform t.ok('seller marks sold', (public.hustle_mark_listing_sold(lid) ->> 'sold')::boolean);
  perform t.ok('sold items leave the grid', not exists (select 1 from jsonb_array_elements(public.hustle_list_listings()) x where x ->> 'id' = lid::text));

  -- ---------- portfolio ----------
  r := public.hustle_get_portfolio();
  perform t.ok('portfolio never shows money or invents a rating', r::text !~* 'paise|earn' and r -> 'payerRating' = 'null'::jsonb and (r ->> 'gigsApproved')::int >= 2);
  perform t.ok('portfolio link is off by default and can be turned on', not (r ->> 'publicLink')::boolean and (public.hustle_set_portfolio_public(true) ->> 'publicLink')::boolean);
  perform t.ok('approved work can be attached', jsonb_array_length(public.hustle_preview_application(g2) -> 'attachable') >= 2);
  perform t.as_user(u2);
  perform t.ok('portfolio settings are private', (select count(*) from public.portfolio_settings) = 0);

  -- ---------- anon, direct writes, server-only functions ----------
  foreach tbl in array array['brands', 'gigs', 'gig_campuses', 'saved_gigs', 'applications', 'work_milestones', 'proofs', 'reviews', 'disputes', 'earnings',
      'payout_methods', 'withdrawals', 'withdrawal_allocations', 'tds_entries', 'ledger_entries', 'gst_invoices', 'listings', 'portfolio_settings'] loop
    perform t.as_anon();
    perform t.denied('anon cannot read ' || tbl, 'select * from public.' || tbl, '42501');
    perform t.denied('anon cannot write ' || tbl, 'delete from public.' || tbl, '42501');
    perform t.as_user(u1);
    perform t.denied('students cannot insert into ' || tbl, 'insert into public.' || tbl || ' default values', '42501');
    perform t.denied('students cannot delete from ' || tbl, 'delete from public.' || tbl, '42501');
    perform t.as_admin();
    perform t.ok('no update grant on ' || tbl, not has_any_column_privilege('authenticated', 'public.' || tbl, 'update'));
  end loop;
  perform t.ok('anon can run no hustle function', not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'hustle\_%' and has_function_privilege('anon', p.oid, 'execute')));
  select string_agg(p.proname, ',' order by p.proname) into s from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'hustle\_%' and not has_function_privilege('authenticated', p.oid, 'execute');
  perform t.ok('server-only functions are exactly these', s = 'hustle_confirm_penny_drop,hustle_earnings_tick,hustle_fund_escrow,hustle_mark_pan_name_verified,hustle_mark_tds_certificate_issued,hustle_payout_mark_sent,hustle_payout_pan,hustle_payout_queue,hustle_payout_set_status,hustle_reverse_release');
  perform t.as_user(u1);
  perform t.denied('students cannot call private money helpers', format('select private.approve_work(%L, now(), 1, 0, 0, 0)', a1), '42501');
  perform t.denied('students cannot post to the ledger', 'select private.post_txn(''x'', ''[]'')', '42501');
  perform t.denied('students cannot ask for anyone''s lifetime earnings', format('select private.lifetime_earned(%L)', u2), '42501');

  -- deleting an account removes the student's rows but keeps the financial record
  perform t.as_admin();
  delete from auth.users where id = u1;
  perform t.ok('account deletion cascades', (select count(*) from public.applications where student_id = u1) = 0 and (select count(*) from private.pan_vault where user_id = u1) = 0);
  perform t.ok('ledger and invoices remain', exists (select 1 from public.ledger_entries where owner_id = u1::text) and exists (select 1 from public.gst_invoices where student_id = u1));

  perform t.finish();
end $$;
