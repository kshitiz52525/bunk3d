do $$
declare
  c uuid := 'c0000000-0000-0000-0000-0000000000f2';
  u1 uuid := '12000000-0000-0000-0000-000000000001';
  u2 uuid := '12000000-0000-0000-0000-000000000002';
  r record;
begin
  insert into public.campuses (id, slug, short, name, city, verify_method, status, wave) values (c, 'test-f', 'TF', 'Test F', 'Bengaluru', 'id', 'live', 3);
  insert into auth.users (id, aud, role, email) values (u1, 'authenticated', 'authenticated', 'f1@x.test'), (u2, 'authenticated', 'authenticated', 'f2@x.test');
  update public.users set campus_id = c, verified_status = 'verified' where id in (u1, u2);

  -- HANDOFF section 4 worked examples (paise), student past the free first Rs 1,000
  select * into r from private.take_home(250000, 'paid', 500000);  perform t.ok('2500 paid: 125 + 22.50 = 2352.50', r.fee_paise = 12500 and r.gst_paise = 2250 and r.take_home_paise = 235250);
  select * into r from private.take_home(80000, 'club', 500000);   perform t.ok('800 club: 20 + 3.60 = 776.40', r.fee_paise = 2000 and r.gst_paise = 360 and r.take_home_paise = 77640);
  select * into r from private.take_home(100000, 'club', 500000);  perform t.ok('1000 club: 25 + 4.50 = 970.50', r.fee_paise = 2500 and r.gst_paise = 450 and r.take_home_paise = 97050);
  select * into r from private.take_home(120000, 'paid', 0);       perform t.ok('1200 first gig: 10 + 1.80 = 1188.20', r.waived_paise = 100000 and r.fee_paise = 1000 and r.gst_paise = 180 and r.take_home_paise = 118820);
  select * into r from private.take_home(200000, 'paid', 2500000); perform t.ok('3% after 25000 lifetime', r.fee_rate_bp = 300 and r.fee_paise = 6000);
  select * into r from private.take_home(10000000, 'paid', 500000); perform t.ok('fee capped at 1000 before GST', r.fee_paise = 100000 and r.gst_paise = 18000);
  select * into r from private.take_home(300000, 'referral', 0);   perform t.ok('referral free', r.fee_paise = 0 and r.take_home_paise = 300000);
  select * into r from private.take_home(300000, 'volunteer', 0);  perform t.ok('volunteer free', r.fee_paise = 0);
  select * into r from private.price_ticket(19900, 1);             perform t.ok('199 ticket: 9.95 + 1.79 = 210.74', r.platform_fee_paise = 995 and r.gst_paise = 179 and r.total_paise = 21074);
  select * into r from private.price_ticket(0, 1);                 perform t.ok('free ticket costs nothing', r.total_paise = 0);
  perform t.denied('negative pay is rejected', 'select * from private.take_home(-1, ''paid'', 0)', 'P0001');

  -- Standing
  perform t.ok('no strikes: none', private.restriction(u1) = 'none');
  insert into public.strikes (user_id, reason) values (u1, 'one');
  perform t.ok('1 strike is a warning only', private.restriction(u1) = 'none' and private.active_strikes(u1) = 1);
  insert into public.strikes (user_id, reason) values (u1, 'two');
  perform t.ok('2 strikes mute', private.restriction(u1) = 'muted');
  perform t.as_user(u1);
  perform t.ok('muted student cannot post', not private.can_post());
  perform t.as_admin();
  update public.strikes set created_at = now() - interval '25 hours' where user_id = u1;
  perform t.ok('mute ends after 24 hours', private.restriction(u1) = 'none');
  insert into public.strikes (user_id, reason) values (u1, 'three');
  perform t.ok('3 strikes ban for 7 days', private.restriction(u1) = 'banned');
  insert into public.strikes (user_id, reason) values (u1, 'four');
  perform t.ok('4 strikes remove', private.restriction(u1) = 'removed');
  update public.strikes set expires_at = now() - interval '1 minute' where user_id = u1;
  perform t.ok('strikes expire', private.restriction(u1) = 'none' and private.active_strikes(u1) = 0);
  update public.strikes set expires_at = now() + interval '1 day', revoked_at = now() where user_id = u1;
  perform t.ok('revoked strikes do not count', private.active_strikes(u1) = 0);
  perform t.ok('new strikes expire after 90 days by default', (select bool_and(true) from public.strikes) and (select column_default like '%90 days%' from information_schema.columns where table_name = 'strikes' and column_name = 'expires_at'));

  -- Privacy of strikes, blocks, reports
  insert into public.blocks values (u2, u1);
  insert into public.reports (reporter_id, target_kind, target_id, reason) values (u2, 'user', u1::text, 'spam');
  perform t.ok('blocked_between works both ways', private.blocked_between(u1, u2) and private.blocked_between(u2, u1));
  perform t.as_user(u1);
  perform t.ok('you cannot see who blocked you', (select count(*) from public.blocks) = 0);
  perform t.ok('you cannot see who reported you', (select count(*) from public.reports) = 0);
  perform t.ok('you see your own strikes', (select count(*) from public.strikes) = 4);
  perform t.denied('students cannot add strikes', format('insert into public.strikes (user_id, reason) values (%L, %L)', u2, 'x'), '42501');
  perform t.denied('students cannot write blocks directly', format('insert into public.blocks values (%L, %L)', u1, u2), '42501');
  perform t.denied('students cannot call money helpers directly', 'select * from private.take_home(1, ''paid'', 0)', '42501');
  perform t.as_user(u2);
  perform t.ok('you see who you blocked', (select count(*) from public.blocks) = 1);
  perform t.ok('you see no one else strikes', (select count(*) from public.strikes) = 0);

  perform t.finish();
end $$;
