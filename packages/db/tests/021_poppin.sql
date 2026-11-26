do $$
declare
  ca uuid := 'b2000000-0000-0000-0000-00000000010a';
  cb uuid := 'b2000000-0000-0000-0000-00000000010b';
  u1 uuid := 'b2000000-0000-0000-0000-000000000101';
  u2 uuid := 'b2000000-0000-0000-0000-000000000102';
  u3 uuid := 'b2000000-0000-0000-0000-000000000103';  -- pending verification
  u4 uuid := 'b2000000-0000-0000-0000-000000000104';  -- other campus
  u5 uuid := 'b2000000-0000-0000-0000-000000000105';
  u6 uuid := 'b2000000-0000-0000-0000-000000000106';
  u7 uuid := 'b2000000-0000-0000-0000-000000000107';  -- student lead of club1
  admin_a uuid := 'b2000000-0000-0000-0000-0000000001a1';
  admin_b uuid := 'b2000000-0000-0000-0000-0000000001a2';
  lead1 uuid := 'b2000000-0000-0000-0000-0000000001a3';  -- staff club lead of club1
  lead2 uuid := 'b2000000-0000-0000-0000-0000000001a4';  -- staff club lead of club2
  club1 uuid := 'b2000000-0000-0000-0001-000000000101';
  club2 uuid := 'b2000000-0000-0000-0001-000000000102';
  e_one uuid := 'b2000000-0000-0000-0002-000000000001';   -- free, 1 seat, this week
  e_paid uuid := 'b2000000-0000-0000-0002-000000000002';  -- paid 199, in 9 days
  e_soon uuid := 'b2000000-0000-0000-0002-000000000003';  -- paid, in 1 day
  e_team uuid := 'b2000000-0000-0000-0002-000000000004';  -- free team event
  e_past uuid := 'b2000000-0000-0000-0002-000000000005';
  e_b uuid := 'b2000000-0000-0000-0002-000000000006';     -- other campus
  e_door uuid := 'b2000000-0000-0000-0002-000000000007';  -- free, starting now (check-in)
  e_small uuid := 'b2000000-0000-0000-0002-000000000008'; -- paid, 1 seat
  e_new uuid;
  u uuid; r jsonb; j jsonb; q jsonb; pay uuid; tk uuid; tk1 uuid; tk2 uuid; tk3 uuid; ptk uuid; sec text; sec2 text; sec3 text;
  w bigint; p_now text; p_old text; p_prev text; p2_early text; p2_late text; p3 text; team uuid; code text; n int;
begin
  insert into public.campuses (id, slug, short, name, city, verify_method, status, wave) values
    (ca, 'b2-pop-a', 'B2PA', 'B2 Poppin A', 'Bengaluru', 'id', 'live', 3), (cb, 'b2-pop-b', 'B2PB', 'B2 Poppin B', 'Bengaluru', 'id', 'live', 3);
  foreach u in array array[u1, u2, u3, u4, u5, u6, u7] loop
    insert into auth.users (id, aud, role, email) values (u, 'authenticated', 'authenticated', u::text || '@b2.test');
    update public.users set campus_id = case when u = u4 then cb else ca end, verified_status = case when u = u3 then 'pending' else 'verified' end where id = u;
    insert into public.profiles (user_id, campus_id, name, username, degree, dept, year)
    values (u, case when u = u4 then cb else ca end, 'Aarav Num' || right(u::text, 1), 'b2p' || right(u::text, 2), 'B.Tech', 'CSE', '3rd');
  end loop;
  insert into public.clubs (id, campus_id, slug, short, name, category) values (club1, ca, 'b2-gdg', 'B2G', 'B2 Dev Club', 'Tech'), (club2, ca, 'b2-music', 'B2M', 'B2 Music', 'Cultural');
  foreach u in array array[admin_a, admin_b, lead1, lead2] loop
    insert into auth.users (id, aud, role, email, raw_app_meta_data) values (u, 'authenticated', 'authenticated', u::text || '@b2.test', '{"staff": true}');
  end loop;
  insert into public.staff_members (user_id, name, role, campus_id, club_id) values
    (admin_a, 'Admin A', 'college_admin', ca, null), (admin_b, 'Admin B', 'college_admin', cb, null),
    (lead1, 'Lead One', 'club_lead', ca, club1), (lead2, 'Lead Two', 'club_lead', ca, club2);
  insert into public.club_members (club_id, user_id, role) values (club1, u7, 'lead');

  insert into public.events (id, campus_id, host_club_id, host_name, title, category, venue, starts_at, ends_at, doors_at, rsvp_by, capacity, price_paise, team_event, created_by)
  select v.id, v.campus, v.club, 'B2 Dev Club', v.title, v.cat, 'Hall', now() + v.s, now() + v.s + interval '3 hours', now() + v.s - interval '30 minutes', now() + v.s, v.cap, v.price, v.team, lead1
  from (values
    (e_one, ca, club1, 'One seat', 'Cultural', interval '3 days', 1, null::bigint, false),
    (e_paid, ca, club1, 'Fest night', 'Fest', interval '9 days', 500, 19900::bigint, false),
    (e_soon, ca, club1, 'Tomorrow gig', 'Fest', interval '1 day', 500, 19900::bigint, false),
    (e_team, ca, club1, 'Hackathon', 'Tech', interval '4 days', 100, null::bigint, true),
    (e_past, ca, club1, 'Old hack', 'Tech', interval '-5 days', 100, null::bigint, true),
    (e_b, cb, null::uuid, 'Elsewhere', 'Tech', interval '3 days', 100, null::bigint, false),
    (e_door, ca, club1, 'Doors open', 'Workshop', interval '10 minutes', null::int, null::bigint, false),
    (e_small, ca, club1, 'Small paid', 'Fest', interval '8 days', 1, 10000::bigint, false)
  ) as v(id, campus, club, title, cat, s, cap, price, team);

  perform t.ok('every public table has row level security', (select count(*) from pg_tables where schemaname = 'public' and not rowsecurity) = 0);

  -- QR signature: the same vector core ticketQrPayload is tested with
  perform t.ok('SQL and TypeScript produce the same ticket code',
    private.poppin_qr_sig('b2-shared-vector-secret', 'b2000000-0000-0000-0000-0000000000f1', 30000000) = '64a91d7557f893e83f1867b9cd75897e');

  -- Anonymous visitors
  perform t.as_anon();
  foreach p_now in array array['events', 'tickets', 'checkins', 'event_waitlist', 'seat_holds', 'ticket_payments', 'teams', 'team_members', 'event_placements', 'certificates', 'event_ratings'] loop
    perform t.denied('anon cannot read ' || p_now, 'select 1 from public.' || p_now, '42501');
  end loop;
  perform t.denied('anon cannot list events', $q$select public.poppin_events('week')$q$, '42501');
  perform t.denied('anon cannot rsvp', format('select public.poppin_rsvp(%L)', e_one), '42501');
  perform t.denied('anon cannot use the host console', 'select public.poppin_host_events()', '42501');
  perform t.denied('anon cannot confirm payments', format('select public.poppin_confirm_payment(%L, %L, ''x'', 1)', e_one, u1), '42501');

  -- Browsing (pending students included)
  perform t.as_user(u3);
  r := public.poppin_events('week');
  perform t.ok('pending students browse this week', exists (select 1 from jsonb_array_elements(r) x where x ->> 'id' = e_one::text));
  perform t.ok('upcoming holds events a week or more away', exists (select 1 from jsonb_array_elements(public.poppin_events('upcoming')) x where x ->> 'id' = e_paid::text));
  perform t.ok('past holds ended events', exists (select 1 from jsonb_array_elements(public.poppin_events('past')) x where x ->> 'id' = e_past::text and x ->> 'status' = 'ended'));
  perform t.ok('category filter works', (select count(*) = 1 and bool_and(x ->> 'category' = 'Cultural') from jsonb_array_elements(public.poppin_events('week', 'Cultural')) x));
  perform t.ok('other campus events are hidden', public.poppin_event(e_b) is null and (select count(*) from public.events where id = e_b) = 0);
  perform t.denied('other campus events cannot be joined', format('select public.poppin_rsvp(%L)', e_b), 'P0001');
  perform t.denied('the creator id is not readable', 'select created_by from public.events', '42501');
  perform t.denied('students cannot write events', format('update public.events set price_paise = 1 where id = %L', e_paid), '42501');

  -- RSVP, waitlist, 2 hour hold
  perform t.as_user(u1);
  j := public.poppin_rsvp(e_one);
  tk := (j ->> 'ticketId')::uuid;
  perform t.ok('free RSVP issues a ticket', j ->> 'status' = 'going' and tk is not null);
  perform t.ok('a second RSVP says already', public.poppin_rsvp(e_one) ->> 'reason' = 'already');
  perform t.as_user(u3);
  perform t.ok('full event: pending student joins the waitlist first', public.poppin_rsvp(e_one) = '{"ok":true,"status":"waitlist","position":1}'::jsonb);
  perform t.as_user(u2);
  perform t.ok('second in line', (public.poppin_rsvp(e_one) ->> 'position')::int = 2);
  j := public.poppin_event(e_one);
  perform t.ok('waitlisted view', j ->> 'my' = 'waitlist' and j ->> 'status' = 'full' and (j ->> 'waitlistPosition')::int = 2 and (j ->> 'waitlistCount')::int = 2 and (j ->> 'goingCount')::int = 1);
  perform t.denied('cannot write the waitlist directly', format('delete from public.event_waitlist where event_id = %L', e_one), '42501');
  perform t.ok('only my waitlist row is visible', (select count(*) from public.event_waitlist) = 1);
  perform t.as_user(u1);
  perform t.ok('cancelling a free ticket refunds nothing', public.poppin_cancel_rsvp(e_one) = '{"refundPaise":0}'::jsonb);
  perform t.as_admin();
  perform t.ok('the freed seat is held 2 hours for the first in line',
    (select hold_until - offered_at = interval '2 hours' from public.event_waitlist where event_id = e_one and user_id = u3)
    and (select offered_at is null from public.event_waitlist where event_id = e_one and user_id = u2));
  perform t.as_user(u5);
  perform t.ok('a held seat cannot be taken by someone else', public.poppin_rsvp(e_one) ->> 'status' = 'waitlist');
  perform public.poppin_cancel_rsvp(e_one);
  perform t.as_user(u3);
  j := public.poppin_event(e_one);
  perform t.ok('the offered student sees it open with a hold time', j ->> 'my' = 'none' and j ->> 'status' = 'open' and j ? 'waitlistHoldUntil');
  perform t.as_admin();
  update public.event_waitlist set hold_until = now() - interval '1 second' where event_id = e_one and user_id = u3;
  perform t.as_user(u2);
  j := public.poppin_event(e_one);
  perform t.ok('a lapsed hold passes to the next in line at read time', j ->> 'my' = 'none' and j ? 'waitlistHoldUntil');
  perform t.as_user(u3);
  perform t.ok('the lapsed student is off the list', (select count(*) from public.event_waitlist) = 0 and public.poppin_event(e_one) ->> 'status' = 'full');
  perform t.as_user(u2);
  perform t.ok('claiming the held seat gives a ticket', public.poppin_rsvp(e_one) ->> 'status' = 'going');
  perform t.ok('claiming leaves the waitlist', (select count(*) from public.event_waitlist) = 0);

  -- Ticket privacy
  perform t.as_user(u2);
  j := public.poppin_ticket(e_one);
  perform t.ok('my ticket carries the QR secret', length(j ->> 'qrSecret') = 64 and j ->> 'status' = 'valid' and j ->> 'holderName' = 'Aarav Num2');
  perform t.ok('I read only my own ticket rows', (select count(*) from public.tickets) = 1);
  perform t.denied('ticket secrets are not readable', 'select * from private.ticket_secrets', '42501');
  perform t.denied('cannot issue myself a ticket', format('insert into public.tickets (event_id, user_id) values (%L, %L)', e_paid, u2), '42501');
  perform t.denied('cannot mark myself checked in', 'update public.tickets set status = ''used''', '42501');
  perform t.denied('students cannot issue via the helper', format('select private.poppin_issue(%L, %L, null, null)', e_paid, u2), '42501');
  perform t.denied('check-in records are not readable', 'select * from public.checkins', '42501');

  -- Paid tickets
  perform t.as_user(u1);
  perform t.ok('paid events refuse a plain RSVP', public.poppin_rsvp(e_paid) ->> 'reason' = 'payment_required');
  perform t.ok('free events have no quote', public.poppin_quote(e_team) is null);
  perform t.ok('cannot pay without a seat hold', public.poppin_create_order(e_paid, 'upi') ->> 'reason' = 'hold_expired');
  q := public.poppin_quote(e_paid);
  perform t.ok('Rs 199 is 9.95 fee + 1.79 GST = 210.74',
    q -> 'price' = '{"pricePaise":19900,"qty":1,"subtotalPaise":19900,"platformFeePaise":995,"gstPaise":179,"totalPaise":21074}'::jsonb);
  j := public.poppin_create_order(e_paid, 'upi');
  pay := (j ->> 'paymentId')::uuid;
  perform t.ok('order carries the server amount', (j ->> 'amountPaise')::int = 21074 and not (j ->> 'paid')::boolean);
  perform t.ok('asking again reuses the open order', (public.poppin_create_order(e_paid, 'card') ->> 'paymentId')::uuid = pay);
  perform t.denied('the client cannot mark its payment successful', format('select public.poppin_confirm_payment(%L, %L, ''pay_fake'', 21074)', pay, u1), '42501');
  perform t.denied('the client cannot update payments', 'update public.ticket_payments set status = ''paid''', '42501');
  perform t.denied('the client cannot insert payments', format('insert into public.ticket_payments (event_id, user_id, method, subtotal_paise, platform_fee_paise, gst_paise, total_paise) values (%L, %L, ''upi'', 1, 0, 0, 1)', e_paid, u1), '42501');
  perform t.denied('the client cannot list or settle refunds', 'select * from public.poppin_refunds_due()', '42501');
  perform t.denied('the client cannot mark refunds done', format('select public.poppin_mark_refunded(%L, ''x'')', pay), '42501');
  perform t.ok('no ticket before confirmation', public.poppin_ticket(e_paid) is null);
  perform t.as_user(u2);
  perform t.ok('payments are private', (select count(*) from public.ticket_payments) = 0 and (select count(*) from public.seat_holds) = 0);
  perform t.as_service();
  perform t.denied('a wrong captured amount is refused', format('select public.poppin_confirm_payment(%L, %L, ''pay_b2_1'', 100)', pay, u1), 'P0001');
  perform t.denied('another user cannot claim the payment', format('select public.poppin_confirm_payment(%L, %L, ''pay_b2_1'', 21074)', pay, u2), 'P0001');
  j := public.poppin_confirm_payment(pay, u1, 'pay_b2_1', 21074);
  ptk := (j ->> 'ticketId')::uuid;
  perform t.ok('the server confirms and issues the ticket', (j ->> 'ok')::boolean and ptk is not null and (j ->> 'paidPaise')::int = 21074);
  perform t.ok('confirming again is the same result', (public.poppin_confirm_payment(pay, u1, 'pay_b2_1', 21074) ->> 'ticketId')::uuid = ptk);
  perform t.as_user(u1);
  perform t.ok('paid ticket shows the amount', (public.poppin_ticket(e_paid) ->> 'paidPaise')::int = 21074);
  j := public.poppin_create_order(e_paid, 'upi');
  perform t.ok('never charged twice for one event', (j ->> 'paid')::boolean and j ->> 'paymentRef' = 'pay_b2_1');
  perform t.ok('full refund offered more than 48h before', (public.poppin_event(e_paid) ->> 'refundIfCancelledPaise')::int = 21074);
  perform t.ok('cancelling more than 48h before refunds everything', (public.poppin_cancel_rsvp(e_paid) ->> 'refundPaise')::int = 21074);
  perform t.ok('ticket and payment are marked for refund', public.poppin_ticket(e_paid) ->> 'status' = 'refunded'
    and (select status = 'refund_due' and refund_paise = 21074 from public.ticket_payments where id = pay));
  perform t.as_service();
  perform t.ok('refund queue lists it', exists (select 1 from public.poppin_refunds_due() d where d.payment_id = pay and d.amount_paise = 21074));
  perform public.poppin_mark_refunded(pay, 'rfnd_b2_1');
  perform t.ok('marked refunded', (select status = 'refunded' and refunded_at is not null from public.ticket_payments where id = pay));

  -- within 48h: no refund
  perform t.as_user(u1);
  perform public.poppin_quote(e_soon);
  pay := (public.poppin_create_order(e_soon, 'netbanking') ->> 'paymentId')::uuid;
  perform t.as_service();
  perform public.poppin_confirm_payment(pay, u1, 'pay_b2_2', 21074);
  perform t.as_user(u1);
  perform t.ok('no refund within 48h', (public.poppin_cancel_rsvp(e_soon) ->> 'refundPaise')::int = 0);
  perform t.ok('the ticket is cancelled all the same', public.poppin_ticket(e_soon) ->> 'status' = 'cancelled');
  perform t.ok('the money stays paid', (select status = 'paid' from public.ticket_payments where id = pay));

  -- holds and sold out
  perform public.poppin_quote(e_small);
  perform t.as_user(u2);
  perform t.ok('a held last seat cannot be quoted by another', public.poppin_quote(e_small) is null);
  perform t.as_admin();
  update public.seat_holds set expires_at = now() - interval '1 second' where event_id = e_small and user_id = u1;
  perform t.as_user(u1);
  perform t.ok('a lapsed hold cannot pay', public.poppin_create_order(e_small, 'upi') ->> 'reason' = 'hold_expired');
  perform public.poppin_quote(e_small);
  pay := (public.poppin_create_order(e_small, 'upi') ->> 'paymentId')::uuid;
  perform t.as_admin();
  update public.seat_holds set expires_at = now() - interval '1 second' where event_id = e_small and user_id = u1;
  perform t.as_user(u2);
  perform public.poppin_quote(e_small);
  j := public.poppin_create_order(e_small, 'upi');
  perform t.as_service();
  perform public.poppin_confirm_payment((j ->> 'paymentId')::uuid, u2, 'pay_b2_3', 10590);
  j := public.poppin_confirm_payment(pay, u1, 'pay_b2_4', 10590);
  perform t.ok('late money for a sold out seat is returned', j ->> 'reason' = 'sold_out' and (select status = 'refund_due' from public.ticket_payments where id = pay));
  perform t.as_user(u5);
  perform t.ok('sold out: no quote', public.poppin_quote(e_small) is null);

  -- host cancel refunds automatically
  perform t.as_user(u2);
  perform t.denied('a student cannot cancel an event', format('select public.poppin_host_cancel_event(%L)', e_small), '42501');
  perform t.as_user(lead2);
  perform t.denied('another club lead cannot cancel it', format('select public.poppin_host_cancel_event(%L)', e_small), '42501');
  perform t.as_user(admin_b);
  perform t.denied('another college admin cannot cancel it', format('select public.poppin_host_cancel_event(%L)', e_small), '42501');
  perform t.as_user(lead1);
  perform t.ok('host cancel refunds paid tickets', (public.poppin_host_cancel_event(e_small) ->> 'refundedCount')::int = 1);
  perform t.ok('cancelling twice does nothing', (public.poppin_host_cancel_event(e_small) ->> 'refundedCount')::int = 0);
  perform t.as_user(u2);
  perform t.ok('ticket refunded after host cancel', public.poppin_ticket(e_small) ->> 'status' = 'refunded' and (select status = 'refund_due' from public.ticket_payments where event_id = e_small));
  perform t.ok('cancelled events cannot be joined', public.poppin_rsvp(e_small) ->> 'reason' = 'cancelled' and public.poppin_event(e_small) ->> 'status' = 'cancelled');
  perform t.ok('ended events cannot be joined', public.poppin_rsvp(e_past) ->> 'reason' = 'ended');

  -- Teams
  perform t.as_user(u1);
  perform t.ok('team name is checked', public.poppin_create_team(e_team, ' ') ->> 'reason' = 'name');
  perform t.ok('only team events take teams', public.poppin_create_team(e_one, 'Nope') ->> 'reason' = 'not_team_event');
  j := public.poppin_create_team(e_team, 'Samosa Stack');
  team := (j -> 'value' ->> 'id')::uuid; code := j -> 'value' ->> 'code';
  perform t.ok('captain starts a team with a 6 character code', (j ->> 'ok')::boolean and length(code) = 6 and (j -> 'value' ->> 'acceptedCount')::int = 1 and not (j -> 'value' ->> 'ready')::boolean);
  perform t.ok('one team per student per event', public.poppin_create_team(e_team, 'Another') ->> 'reason' = 'already_in_team');
  perform t.ok('event shows the team as pending', public.poppin_event(e_team) ->> 'my' = 'team_pending');
  perform t.ok('one member is not enough to register', public.poppin_register_team(team) ->> 'reason' = 'not_ready');
  perform t.ok('unknown username', public.poppin_invite(team, 'nobody.here') ->> 'reason' = 'unknown_user');
  perform t.ok('cannot invite another campus', public.poppin_invite(team, 'b2p04') ->> 'reason' = 'unknown_user');
  perform t.ok('invite by username', (public.poppin_invite(team, '@b2p02') ->> 'ok')::boolean);
  perform t.ok('invite two more', (public.poppin_invite(team, 'b2p03') ->> 'ok')::boolean and (public.poppin_invite(team, 'b2p05') ->> 'ok')::boolean);
  perform t.ok('a team is at most 4', public.poppin_invite(team, 'b2p06') ->> 'reason' = 'full');
  perform t.as_user(u6);
  perform t.ok('a stranger cannot join a full team', public.poppin_join_team(code) ->> 'reason' = 'full');
  perform t.ok('a stranger sees no team rows', (select count(*) from public.teams where id = team) = 0 and (select count(*) from public.team_members where team_id = team) = 0);
  perform t.ok('lookup by code shows the preview', public.poppin_lookup_team(lower(code)) ->> 'captainName' = 'Aarav Num1' and (public.poppin_lookup_team(code) ->> 'spotsOpen')::int = 0);
  perform t.ok('only the captain invites or registers', public.poppin_invite(team, 'b2p07') ->> 'reason' = 'not_captain' and public.poppin_register_team(team) ->> 'reason' = 'not_captain');
  perform t.as_user(u4);
  perform t.ok('a code does not work from another campus', public.poppin_join_team(code) ->> 'reason' = 'no_code' and public.poppin_lookup_team(code) is null);
  perform t.as_user(u2);
  j := public.poppin_join_team(code);
  perform t.ok('an invited student joins with the code and gets a ticket', (j ->> 'ok')::boolean and (j -> 'value' ->> 'ticketId') is not null and public.poppin_ticket(e_team) ->> 'teamName' = 'Samosa Stack');
  perform t.ok('members read their team', (select count(*) from public.teams where id = team) = 1 and (select count(*) from public.team_members where team_id = team) = 4);
  perform t.denied('members cannot write team rows', format('update public.team_members set status = ''captain'' where team_id = %L', team), '42501');
  perform t.denied('members cannot write teams', format('delete from public.teams where id = %L', team), '42501');
  perform t.as_user(u1);
  perform t.ok('team is ready with two', (public.poppin_my_team(e_team) ->> 'ready')::boolean);
  j := public.poppin_register_team(team);
  perform t.ok('free registration goes straight to a ticket', (j ->> 'ok')::boolean and (public.poppin_ticket(e_team) ->> 'id') = j ->> 'ticketId' and (public.poppin_my_team(e_team) ->> 'registered')::boolean);
  perform public.poppin_cancel_rsvp(e_team);
  perform t.as_user(u2);
  perform t.ok('captaincy passes on when the captain leaves', (public.poppin_my_team(e_team) ->> 'captainIsMe')::boolean);

  -- Host: create
  perform t.as_user(u2);
  r := jsonb_build_object('title', 'Quiz night', 'category', 'Tech', 'description', '', 'venue', 'Hall', 'startsAt', floor(extract(epoch from now() + interval '2 days') * 1000),
    'endsAt', floor(extract(epoch from now() + interval '3 days') * 1000), 'capacity', 50, 'ticketKind', 'free', 'teamEvent', false);
  perform t.denied('students cannot create events', format('select public.poppin_host_create_event(%L)', r), '42501');
  perform t.denied('students cannot create for a club they do not lead', format('select public.poppin_host_create_event(%L)', r || jsonb_build_object('hostClubId', club1)), '42501');
  perform t.denied('students cannot list host events', 'select public.poppin_host_events()', '42501');
  perform t.denied('students cannot read attendees', format('select public.poppin_host_attendees(%L)', e_one), '42501');
  perform t.denied('students cannot download door secrets', format('select public.poppin_host_snapshot(%L)', e_one), '42501');
  perform t.denied('students cannot check in', format('select public.poppin_host_checkin(%L, ''x'')', e_one), '42501');
  perform t.denied('students cannot sync scans', format('select public.poppin_host_sync(%L, ''[]'')', e_one), '42501');
  perform t.denied('students cannot publish results', format('select public.poppin_host_publish_results(%L, ''{}'')', e_past), '42501');
  perform t.denied('students cannot open the console event', format('select public.poppin_host_event(%L)', e_one), '42501');
  perform t.as_user(lead1);
  perform t.denied('a club lead cannot host for another club', format('select public.poppin_host_create_event(%L)', r || jsonb_build_object('hostClubId', club2)), '42501');
  perform t.ok('title check', public.poppin_host_create_event(r || '{"title":"x"}') ->> 'reason' = 'title');
  perform t.ok('time check', public.poppin_host_create_event(r || jsonb_build_object('endsAt', r -> 'startsAt')) ->> 'reason' = 'time');
  perform t.ok('price check', public.poppin_host_create_event(r || '{"ticketKind":"paid"}') ->> 'reason' = 'price');
  perform t.ok('capacity check', public.poppin_host_create_event(r || '{"capacity":0}') ->> 'reason' = 'capacity');
  e_new := (public.poppin_host_create_event(r || '{"ticketKind":"paid","pricePaise":5000}') ->> 'id')::uuid;
  perform t.ok('club staff create for their club', (public.poppin_host_event(e_new) ->> 'hostName') = 'B2 Dev Club' and (public.poppin_host_event(e_new) ->> 'pricePaise')::int = 5000);
  perform t.as_user(u7);
  e_new := (public.poppin_host_create_event(r) ->> 'id')::uuid;
  perform t.ok('a student club lead can host', e_new is not null and jsonb_array_length(public.poppin_host_events()) > 1);
  perform t.as_user(admin_a);
  perform t.ok('college admin sees the campus events only', exists (select 1 from jsonb_array_elements(public.poppin_host_events()) x where x ->> 'id' = e_one::text)
    and not exists (select 1 from jsonb_array_elements(public.poppin_host_events()) x where x ->> 'id' = e_b::text));
  perform t.ok('college admin creates a college event', public.poppin_host_create_event(r) ->> 'ok' = 'true');
  perform t.as_user(lead2);
  perform t.ok('another club lead manages none of these', jsonb_array_length(public.poppin_host_events()) = 0);

  -- Check-in
  foreach u in array array[u1, u2, u5, u6] loop
    perform t.as_user(u);
    perform public.poppin_rsvp(e_door);
  end loop;
  perform t.as_admin();
  select k.id, s.secret into tk1, sec from public.tickets k join private.ticket_secrets s on s.ticket_id = k.id where k.event_id = e_door and k.user_id = u1;
  select k.id, s.secret into tk2, sec2 from public.tickets k join private.ticket_secrets s on s.ticket_id = k.id where k.event_id = e_door and k.user_id = u2;
  select k.id, s.secret into tk3, sec3 from public.tickets k join private.ticket_secrets s on s.ticket_id = k.id where k.event_id = e_door and k.user_id = u5;
  perform t.ok('each ticket has its own secret', sec <> sec2 and sec2 <> sec3);
  w := floor(extract(epoch from now()) / 60);
  p_now := 'b3:' || tk1 || ':' || w || ':' || private.poppin_qr_sig(sec, tk1::text, w);
  p_old := 'b3:' || tk1 || ':' || (w - 5) || ':' || private.poppin_qr_sig(sec, tk1::text, w - 5);
  p_prev := 'b3:' || tk1 || ':' || (w + 5) || ':' || private.poppin_qr_sig(sec, tk1::text, w + 5);
  p2_early := 'b3:' || tk2 || ':' || (w - 30) || ':' || private.poppin_qr_sig(sec2, tk2::text, w - 30);
  p2_late := 'b3:' || tk2 || ':' || (w - 10) || ':' || private.poppin_qr_sig(sec2, tk2::text, w - 10);
  p3 := 'b3:' || tk3 || ':' || w || ':' || private.poppin_qr_sig(sec3, tk3::text, w);

  perform t.as_user(lead1);
  j := public.poppin_host_snapshot(e_door);
  perform t.ok('snapshot has every live ticket with its secret', jsonb_array_length(j -> 'tickets') = 4
    and exists (select 1 from jsonb_array_elements(j -> 'tickets') x where x ->> 'ticketId' = tk1::text and x ->> 'secret' = sec and not (x ->> 'checkedIn')::boolean));
  perform t.ok('malformed code', public.poppin_host_checkin(e_door, 'hello') ->> 'reason' = 'malformed');
  perform t.ok('unknown ticket', public.poppin_host_checkin(e_door, 'b3:zz:1:ab') ->> 'reason' = 'unknown_ticket');
  perform t.ok('forged signature', public.poppin_host_checkin(e_door, 'b3:' || tk1 || ':' || w || ':' || repeat('0', 32)) ->> 'reason' = 'bad_signature');
  perform t.ok('signature from another ticket secret', public.poppin_host_checkin(e_door, 'b3:' || tk1 || ':' || w || ':' || split_part(p3, ':', 4)) ->> 'reason' = 'bad_signature');
  perform t.ok('code from the future', public.poppin_host_checkin(e_door, p_prev) ->> 'reason' = 'bad_signature');
  j := public.poppin_host_checkin(e_door, p_old);
  perform t.ok('a screenshot from 5 minutes ago has expired', j ->> 'reason' = 'expired' and (j ->> 'expiredMinutes')::int >= 3);
  perform t.ok('wrong event', public.poppin_host_checkin(e_one, p_now) ->> 'reason' = 'wrong_event');
  j := public.poppin_host_checkin(e_door, p_now);
  perform t.ok('a fresh code checks in', (j ->> 'ok')::boolean and j ->> 'holderName' = 'Aarav Num1');
  perform t.ok('the same ticket cannot enter twice', public.poppin_host_checkin(e_door, p_now) ->> 'reason' = 'already_checked_in');

  -- offline sync, judged at the scan time; the earliest scan wins
  j := public.poppin_host_sync(e_door, jsonb_build_array(jsonb_build_object('payload', p2_late, 'scannedAtMs', (w - 10) * 60000 + 5000)));
  perform t.ok('an offline scan is judged at its own time', (j -> 0 ->> 'ok')::boolean);
  j := public.poppin_host_sync(e_door, jsonb_build_array(jsonb_build_object('payload', p2_early, 'scannedAtMs', (w - 30) * 60000 + 5000)));
  perform t.ok('an earlier scan from another device wins', (j -> 0 ->> 'ok')::boolean);
  j := public.poppin_host_sync(e_door, jsonb_build_array(
    jsonb_build_object('payload', p2_late, 'scannedAtMs', (w - 10) * 60000 + 5000),
    jsonb_build_object('payload', p2_early, 'scannedAtMs', (w - 30) * 60000 + 5000)));
  perform t.ok('replaying the same scans is harmless', j -> 0 ->> 'reason' = 'already_checked_in' and j -> 1 ->> 'reason' = 'already_checked_in');
  perform t.as_admin();
  perform t.ok('the stored check-in is the earliest one', (select scanned_at = to_timestamp(((w - 30) * 60000 + 5000) / 1000.0) and scanned_by = lead1 from public.checkins where ticket_id = tk2)
    and (select checked_in_at = to_timestamp(((w - 30) * 60000 + 5000) / 1000.0) from public.tickets where id = tk2));
  perform t.as_user(u5);
  perform public.poppin_cancel_rsvp(e_door);
  perform t.as_user(lead1);
  perform t.ok('a cancelled ticket is refused', public.poppin_host_checkin(e_door, p3) ->> 'reason' = 'cancelled');
  j := public.poppin_host_attendees(e_door);
  perform t.ok('attendees show names and status only',
    (select count(*) from jsonb_array_elements(j) x where x ->> 'status' = 'checked_in') = 2
    and (select count(*) from jsonb_array_elements(j) x where x ->> 'status' = 'cancelled') = 1
    and not exists (select 1 from jsonb_array_elements(j) x, jsonb_object_keys(x) k where k not in ('ticketId', 'name', 'initials', 'teamName', 'status', 'checkedInAt')));
  perform t.ok('host counts', exists (select 1 from jsonb_array_elements(public.poppin_host_events()) x where x ->> 'id' = e_door::text and (x ->> 'attendeeCount')::int = 3 and (x ->> 'checkedInCount')::int = 2));

  -- Results and certificates
  perform t.as_admin();
  tk1 := private.poppin_issue(e_past, u1, null, null);
  tk2 := private.poppin_issue(e_past, u2, null, null);
  update public.tickets set status = 'used' where id in (tk1, tk2);
  perform t.as_user(u1);
  perform t.ok('nothing shows before publishing', not (public.poppin_results(e_past) ->> 'published')::boolean);
  perform public.poppin_rate(e_past, 4);
  perform public.poppin_rate(e_past, 9);
  perform t.ok('attendees can rate; out of range is ignored', (public.poppin_results(e_past) ->> 'myRating')::int = 4);
  perform t.as_user(u6);
  perform public.poppin_rate(e_past, 5);
  perform t.ok('someone without a ticket cannot rate', (select count(*) from public.event_ratings) = 0);
  perform t.denied('ratings cannot be written directly', format('insert into public.event_ratings values (%L, %L, 5)', e_past, u6), '42501');
  r := jsonb_build_object('ofTeams', 31, 'certificateTitle', 'Certificate of merit', 'signedBy', 'B2 Dev Club', 'placements', jsonb_build_array(
    jsonb_build_object('place', 1, 'teamName', 'Byte Me', 'membersLabel', 'A +2', 'ticketIds', '[]'::jsonb),
    jsonb_build_object('place', 2, 'teamName', 'Samosa Stack', 'membersLabel', 'B +1', 'ticketIds', jsonb_build_array(tk1), 'project', 'QueueLess')));
  perform t.as_user(lead1);
  perform t.ok('cannot publish before the event ends', public.poppin_host_publish_results(e_paid, r) ->> 'reason' = 'not_ended');
  perform t.ok('placements are required', public.poppin_host_publish_results(e_past, '{"ofTeams":3,"placements":[]}') ->> 'reason' = 'invalid');
  perform t.ok('ofTeams cannot be less than placements', public.poppin_host_publish_results(e_past, r || '{"ofTeams":1}') ->> 'reason' = 'invalid');
  perform t.ok('a running event has no results yet', public.poppin_host_publish_results(e_door, r) ->> 'reason' = 'not_ended');
  perform t.ok('foreign ticket ids are invalid', public.poppin_host_publish_results(e_past, jsonb_set(r, '{placements,1,ticketIds}', jsonb_build_array(tk))) ->> 'reason' = 'invalid');
  perform t.ok('publishing issues certificates', public.poppin_host_publish_results(e_past, r) = '{"ok":true,"certificatesIssued":1}'::jsonb);
  perform t.as_user(u1);
  j := public.poppin_results(e_past);
  perform t.ok('winner sees placement, podium and certificate', (j -> 'myPlacement' ->> 'place')::int = 2 and (j -> 'myPlacement' ->> 'ofTeams')::int = 31
    and jsonb_array_length(j -> 'podium') = 2 and (j -> 'certificate' ->> 'addedToProfile')::boolean);
  perform t.ok('certificate is on the profile', jsonb_array_length(public.poppin_my_certificates()) = 1 and (select count(*) from public.certificates) = 1);
  perform t.ok('past list shows my place', exists (select 1 from jsonb_array_elements(public.poppin_events('past')) x where x ->> 'id' = e_past::text and (x ->> 'myPlace')::int = 2));
  perform t.denied('certificates cannot be forged', format('insert into public.certificates (event_id, user_id, title, issued_by, verify_code) values (%L, %L, ''x'', ''y'', ''z'')', e_past, u1), '42501');
  perform t.denied('placement ticket ids are not readable', 'select ticket_ids from public.event_placements', '42501');
  perform t.denied('placements cannot be edited', 'update public.event_placements set place = 1', '42501');
  perform t.as_user(u2);
  perform t.ok('others see the podium but no certificate', jsonb_array_length(public.poppin_results(e_past) -> 'podium') = 2 and not (public.poppin_results(e_past) ? 'certificate')
    and (select count(*) from public.certificates) = 0);
  perform t.as_user(u4);
  perform t.ok('other campus sees no results', public.poppin_results(e_past) is null and (select count(*) from public.event_placements where event_id = e_past) = 0);

  perform t.as_service();
  perform t.ok('the waitlist job runs', public.poppin_process_waitlists() >= 0);
  perform t.as_user(u1);
  perform t.denied('students cannot run the job', 'select public.poppin_process_waitlists()', '42501');
  perform t.ok('my tickets are newest event first and mine only',
    (select (public.poppin_my_tickets() -> 0 ->> 'startsAt')::bigint >= (public.poppin_my_tickets() -> -1 ->> 'startsAt')::bigint)
    and (select bool_and(user_id = u1) from public.tickets));

  perform t.finish();
end $$;
