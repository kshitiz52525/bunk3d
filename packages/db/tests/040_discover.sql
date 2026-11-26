do $$
declare
  ca uuid := 'd4000000-0000-0000-0000-00000000000a';
  cb uuid := 'd4000000-0000-0000-0000-00000000000b';
  me uuid := 'd4100000-0000-0000-0000-000000000001';
  fr uuid := 'd4100000-0000-0000-0000-000000000002';  -- becomes my connection
  st uuid := 'd4100000-0000-0000-0000-000000000003';  -- stranger, same campus
  bl uuid := 'd4100000-0000-0000-0000-000000000004';  -- connection who gets blocked
  nv uuid := 'd4100000-0000-0000-0000-000000000005';  -- not verified
  ob uuid := 'd4100000-0000-0000-0000-000000000006';  -- other campus
  kid uuid := 'd4100000-0000-0000-0000-000000000007'; -- verified but under 18 on record
  mu uuid := 'd4100000-0000-0000-0000-000000000008';  -- gets muted
  sp1 uuid := 'd4200000-0000-0000-0000-000000000001';
  sp2 uuid := 'd4200000-0000-0000-0000-000000000002';
  spb uuid := 'd4200000-0000-0000-0000-000000000003';
  club uuid := 'd4300000-0000-0000-0000-000000000001';
  everyone uuid[]; x uuid; j jsonb; j2 jsonb; r record; n int; i1 text; i2 text; i3 text;
  m1 uuid; m2 uuid; m3 uuid; mc uuid; mk uuid;
  tbl text; ok_ boolean; lat0 float8 := 13.06291; lng0 float8 := 77.58701;
  today date := (now() at time zone 'Asia/Kolkata')::date;
begin
  everyone := array[me, fr, st, bl, nv, ob, kid, mu];
  insert into public.campuses (id, slug, short, name, city, verify_method, status, wave, lat, lng) values
    (ca, 'd4-test-a', 'D4A', 'D4 Alpha University', 'Bengaluru', 'id', 'live', 1, 13.0612, 77.5845),
    (cb, 'd4-test-b', 'D4B', 'D4 Beta University', 'Bengaluru', 'id', 'live', 1, null, null);
  foreach x in array everyone loop
    insert into auth.users (id, aud, role, email) values (x, 'authenticated', 'authenticated', 'd4' || right(x::text, 2) || '@x.test');
  end loop;
  update public.users set campus_id = ca, verified_status = 'verified' where id = any (everyone);
  update public.users set campus_id = cb where id = ob;
  update public.users set verified_status = 'pending' where id = nv;
  insert into public.profiles (user_id, campus_id, name, username, degree, dept, year, interests)
  select v.id, case when v.id = ob then cb else ca end, v.name, 'd4.' || lower(split_part(v.name, ' ', 1)), 'B.Tech', 'CSE', v.yr, array['Coding', 'Music', 'Films']
  from (values (me, 'Mia Rao', '3rd'), (fr, 'Farah Khan', '2nd'), (st, 'Sam Stone', '1st'), (bl, 'Bala Iyer', '3rd'),
               (nv, 'Nina Void', '3rd'), (ob, 'Omar Beta', '3rd'), (kid, 'Kid Young', '1st'), (mu, 'Mutu Quiet', '4th')) v(id, name, yr);
  insert into public.user_private (user_id, dob) select unnest(everyone), date '2004-01-01';
  update public.user_private set dob = (today - interval '18 years' + interval '1 day')::date where user_id = kid;
  insert into public.clubs (id, campus_id, slug, short, name, category) values (club, ca, 'd4-club', 'D4C', 'D4 Club', 'Tech');
  insert into public.club_members (club_id, user_id) values (club, me), (club, fr);
  insert into public.spots (id, campus_id, slug, name, category, cat_label, lat, lng, on_campus, busy_label, busy_note, hours, price_band) values
    (sp1, ca, 'd4-cafe', 'D4 Cafe, Hebbal', 'Food', 'Café', 13.0715, 77.5905, false, 'Busy', 'quieter late', 'open till 11 PM', '₹₹'),
    (sp2, ca, 'd4-lib', 'D4 Library', 'Study', 'Study spot', 13.0617, 77.5848, true, 'Quiet', '', '', null),
    (spb, cb, 'd4-other', 'D4 Other Turf', 'Sports', 'Turf', 13.08, 77.59, false, 'Open', '', '', null);
  insert into public.spot_tags (spot_id, label, position) values (sp1, 'Good wifi', 0), (sp1, 'Loud', 1), (spb, 'Parking', 0);

  perform t.ok('every discover table has row level security',
    (select count(*) from pg_tables where schemaname = 'public' and not rowsecurity
       and (tablename like 'spark%' or tablename like 'spot%' or tablename like 'meetup%' or tablename like 'location%')) = 0);

  -- Anonymous visitors --------------------------------------------------------
  perform t.as_anon();
  foreach tbl in array array['spark_prefs','spark_actions','spark_invites','spots','spot_tags','spot_tag_votes','spot_saves','meetups','meetup_members','location_prefs','location_shares','location_share_viewers'] loop
    perform t.denied('anon cannot read ' || tbl, 'select * from public.' || tbl, '42501');
  end loop;
  perform t.denied('anon cannot call spark_deck', 'select public.spark_deck(''Friends'')', '42501');
  perform t.denied('anon cannot call radar_map', 'select public.radar_map()', '42501');
  perform t.denied('anon cannot call locations_shared_with_me', 'select public.locations_shared_with_me()', '42501');
  perform t.denied('anon cannot call start_location_share', 'select public.start_location_share(array[''x''], 15, 1, 1)', '42501');
  perform t.denied('anon cannot call meetup_detail', 'select public.meetup_detail(''x'')', '42501');

  -- Direct writes are denied for signed-in users ------------------------------
  perform t.as_user(me);
  foreach tbl in array array['spark_prefs','spark_actions','spark_invites','spots','spot_tags','spot_tag_votes','spot_saves','meetups','meetup_members','location_prefs','location_shares','location_share_viewers'] loop
    perform t.denied('no direct insert into ' || tbl, 'insert into public.' || tbl || ' default values', '42501');
    perform t.denied('no direct delete from ' || tbl, 'delete from public.' || tbl, '42501');
  end loop;
  perform t.denied('no direct update of prefs', 'update public.spark_prefs set discover_on = true', '42501');
  perform t.denied('no direct update of shares', 'update public.location_shares set expires_at = now()', '42501');
  foreach tbl in array array['spark_actions','spark_invites','meetups','meetup_members'] loop
    perform t.denied('students cannot read ' || tbl || ' at all', 'select * from public.' || tbl, '42501');
  end loop;
  perform t.denied('students cannot run the purge job', 'select public.purge_expired_location_shares()', '42501');
  perform t.denied('students cannot call private helpers', format('select private.connected(%L, %L)', me, fr), '42501');

  -- Spark prefs: off by default, verified 18+ only ----------------------------
  j := public.spark_prefs_get();
  perform t.ok('discover is off by default', (j ->> 'discoverOn') = 'false' and (j ->> 'eligible') = 'true' and j -> 'pausedUntil' = 'null'::jsonb);
  perform t.ok('default intents', j -> 'intents' = '["Friends","Study"]'::jsonb);
  perform t.ok('deck is empty while off', public.spark_deck('Friends') = '[]'::jsonb);
  perform t.denied('cannot connect while off', format('select public.spark_connect(%L)', fr), 'P0001');
  perform t.ok('cannot invite while off', public.spark_send_invite(fr::text, 'Chai run', 'D4 Library', 'Today 5 PM') = '{"ok": false, "reason": "off"}'::jsonb);
  perform t.denied('cannot create a meetup while off', format('select public.create_meetup(''x'', %L, now() + interval ''1 day'', 2, ''campus'', 4)', sp2), 'P0001');
  begin
    perform public.spark_connect(fr::text);
    perform t.ok('connect while off raises Discover is off (no error)', false);
  exception when others then perform t.ok('connect while off raises Discover is off', sqlerrm = 'Discover is off');
  end;
  begin
    perform public.create_meetup('x', sp2::text, now() + interval '1 day', 2, 'campus', 4);
    perform t.ok('meetup while off raises Discover is off (no error)', false);
  exception when others then perform t.ok('meetup while off raises Discover is off', sqlerrm = 'Discover is off');
  end;
  perform t.denied('bad intent rejected', 'select public.spark_prefs_update(''{"intents":["Dating"]}'')', 'P0001');
  perform t.denied('bad year pref rejected', 'select public.spark_prefs_update(''{"year":"older"}'')', 'P0001');

  perform t.as_user(nv);
  j := public.spark_prefs_update('{"discoverOn": true}');
  perform t.ok('unverified cannot switch on', j ->> 'discoverOn' = 'false' and j ->> 'eligible' = 'false');
  perform t.as_user(kid);
  j := public.spark_prefs_update('{"discoverOn": true}');
  perform t.ok('under 18 cannot switch on', j ->> 'discoverOn' = 'false' and j ->> 'eligible' = 'false');

  perform t.as_user(st);
  perform t.ok('nobody sees me before I switch on', public.spark_deck('Friends') = '[]'::jsonb);
  foreach x in array array[me, fr, st, bl, ob, mu] loop
    perform t.as_user(x);
    j := public.spark_prefs_update('{"discoverOn": true, "intents": ["Friends","Study"]}');
    perform t.ok('verified adult switches on ' || right(x::text, 1), j ->> 'discoverOn' = 'true');
  end loop;
  perform t.as_user(me);
  perform t.ok('you read only your own prefs', (select count(*) from public.spark_prefs) = 1);

  -- Deck -----------------------------------------------------------------------
  j := public.spark_deck('Friends');
  perform t.ok('deck has campus students who are on', (select array_agg(e ->> 'id' order by e ->> 'id') from jsonb_array_elements(j) e) = array[fr::text, st::text, bl::text, mu::text]);
  perform t.ok('deck card shape', (select e ->> 'name' = 'Farah Khan' and e ->> 'initials' = 'FK' and e ->> 'year' = '2nd yr' and e ->> 'branch' = 'B.Tech · CSE'
      and e ->> 'prompt' = 'new friends, study partners' and e -> 'common' ? 'D4 Club' and e -> 'common' ? 'Music' and e ->> 'intent' = 'Friends'
      from jsonb_array_elements(j) e where e ->> 'id' = fr::text));
  perform t.ok('deck carries no private fields', j::text !~* 'karma|dob|email|phone|2004');
  perform t.ok('no one in an intent they did not pick', public.spark_deck('Sports') = '[]'::jsonb);
  perform public.spark_prefs_update('{"year": "same"}');
  perform t.ok('year filter same', (select array_agg(e ->> 'id') from jsonb_array_elements(public.spark_deck('Friends')) e) = array[bl::text]);
  perform public.spark_prefs_update('{"year": "plusminus1"}');
  perform t.ok('year filter plus minus one', jsonb_array_length(public.spark_deck('Friends')) = 3);
  perform public.spark_prefs_update('{"year": "any", "priority": "clubs"}');
  perform t.ok('shared clubs first when asked', public.spark_deck('Friends') -> 0 ->> 'id' = fr::text);

  perform t.as_user(fr);
  perform public.spark_prefs_update(jsonb_build_object('pausedUntil', floor(extract(epoch from now() + interval '7 days') * 1000)));
  perform t.ok('a paused user sees no deck', public.spark_deck('Friends') = '[]'::jsonb);
  perform t.as_user(me);
  perform t.ok('a paused user is hidden from decks', not public.spark_deck('Friends')::text like '%' || fr::text || '%');
  perform t.denied('invite to paused user looks like not found', format('select public.spark_send_invite(%L, ''Chai run'', ''D4 Library'', ''Today 5 PM'')', fr), 'P0001');
  perform t.as_user(fr);
  perform t.ok('unpause', public.spark_prefs_update('{"pausedUntil": null}') -> 'pausedUntil' = 'null'::jsonb);

  perform t.as_user(me);
  perform public.spark_pass(st::text);
  perform t.ok('a passed card does not come back', not public.spark_deck('Friends')::text like '%' || st::text || '%');
  perform public.spark_pass('not-a-uuid');
  perform t.as_user(st);
  perform t.ok('passing is silent: the other side still sees me', public.spark_deck('Friends')::text like '%' || me::text || '%');

  perform t.as_user(me);
  perform public.spark_connect(fr::text);
  perform t.ok('connected card leaves the deck', not public.spark_deck('Friends')::text like '%' || fr::text || '%');
  perform t.ok('connect does not use an invite', public.spark_invite_quota() ->> 'left' = '3');
  perform t.ok('one-sided connect is not a connection', public.share_targets() = '[]'::jsonb);
  perform t.denied('cannot connect other campus', format('select public.spark_connect(%L)', ob), 'P0001');
  perform t.denied('cannot connect unverified', format('select public.spark_connect(%L)', nv), 'P0001');
  perform t.denied('cannot connect yourself', format('select public.spark_connect(%L)', me), 'P0001');
  perform t.as_user(fr);
  perform public.spark_connect(me::text);
  perform t.ok('mutual connect is a connection', public.share_targets() -> 0 ->> 'id' = me::text);
  perform t.as_user(me);
  perform public.spark_connect(bl::text);
  perform t.as_user(bl);
  perform public.spark_connect(me::text);
  perform t.as_user(me);
  perform t.ok('two connections', jsonb_array_length(public.share_targets()) = 2);

  -- Shoot your shot -------------------------------------------------------------
  perform t.ok('quota starts at 3, resets at next India midnight',
    public.spark_invite_quota() = jsonb_build_object('left', 3, 'limit', 3, 'resetsAt',
      floor(extract(epoch from ((today + 1)::timestamp at time zone 'Asia/Kolkata')) * 1000)::bigint));
  perform t.ok('invite spots are my campus only, campus first', (select array_agg(e ->> 'id') from jsonb_array_elements(public.spark_invite_spots()) e) = array[sp2::text, sp1::text]);
  perform t.ok('invite spot meta', public.spark_invite_spots() -> 0 ->> 'meta' = 'on campus · quiet' and public.spark_invite_spots() -> 1 ->> 'meta' like '1._ km · busy');
  perform t.ok('no time is not concrete', public.spark_send_invite(st::text, 'Chai run', 'D4 Library', ' ') ->> 'reason' = 'not_concrete');
  perform t.ok('no plan is not concrete', public.spark_send_invite(st::text, '', 'D4 Library', 'Today 5 PM') ->> 'reason' = 'not_concrete');
  perform t.ok('no spot is not concrete', public.spark_send_invite(st::text, 'hey', '', '') ->> 'reason' = 'not_concrete');
  perform t.ok('a made-up place is not a Radar spot', public.spark_send_invite(st::text, 'Chai run', 'my room', 'Today 5 PM') ->> 'reason' = 'not_concrete');
  perform t.ok('another campus spot is refused', public.spark_send_invite(st::text, 'Chai run', 'D4 Other Turf', 'Today 5 PM') ->> 'reason' = 'not_concrete');
  perform t.denied('long message refused', format('select public.spark_send_invite(%L, ''Chai run'', ''D4 Library'', ''Today 5 PM'', repeat(''a'', 141))', st), 'P0001');
  perform t.denied('cannot invite other campus', format('select public.spark_send_invite(%L, ''Chai run'', ''D4 Library'', ''Today 5 PM'')', ob), 'P0001');
  perform t.ok('refusals used no quota', public.spark_invite_quota() ->> 'left' = '3');
  j := public.spark_send_invite(st::text, 'Chai run', 'D4 Cafe, Hebbal', 'Today 5 PM', 'hi');
  perform t.ok('first invite', j ->> 'ok' = 'true' and j ->> 'left' = '2' and (j ->> 'expiresAt')::bigint = floor(extract(epoch from now() + interval '48 hours') * 1000)::bigint);
  perform t.ok('second invite', public.spark_send_invite(fr::text, 'Study sesh', 'D4 Library', 'Tmrw 4 PM') ->> 'left' = '1');
  perform t.ok('third invite', public.spark_send_invite(bl::text, 'Football', 'D4 Library', 'Sat 11 AM') ->> 'left' = '0');
  perform t.ok('fourth refused', public.spark_send_invite(st::text, 'Chai run', 'D4 Library', 'Today 5 PM') = '{"ok": false, "reason": "limit"}'::jsonb);
  perform t.as_admin();
  update public.spark_invites set sent_at = ((today::timestamp) at time zone 'Asia/Kolkata') - interval '1 minute' where from_id = me and to_id = bl;
  perform t.as_user(me);
  perform t.ok('an invite from before India midnight does not count', public.spark_invite_quota() ->> 'left' = '1');

  perform t.as_user(st);
  j := public.spark_invites_list();
  i1 := j -> 'received' -> 0 ->> 'id';
  perform t.ok('receiver sees the plan', jsonb_array_length(j -> 'received') = 1 and j -> 'received' -> 0 ->> 'plan' = 'Chai run'
    and j -> 'received' -> 0 ->> 'where' like 'D4 Cafe, Hebbal · 1._ km' and j -> 'received' -> 0 ->> 'hoursLeft' = '48'
    and j -> 'received' -> 0 ->> 'meta' = '3rd yr CSE · Friends' and j -> 'received' -> 0 ->> 'fromName' = 'Mia Rao');
  perform t.as_user(mu);
  perform t.ok('a third person sees none of it', public.spark_invites_list() = '{"sent": [], "received": []}'::jsonb);
  perform t.denied('a third person cannot respond', format('select public.spark_respond_invite(%L, ''accept'')', i1), 'P0001');
  perform t.as_user(me);
  perform t.denied('the sender cannot respond', format('select public.spark_respond_invite(%L, ''accept'')', i1), 'P0001');
  j := (select e from jsonb_array_elements(public.spark_invites_list() -> 'sent') e where e ->> 'id' = i1);
  perform t.as_user(st);
  perform public.spark_respond_invite(i1, 'decline');
  perform public.spark_respond_invite(i1, 'accept');  -- second reply ignored
  perform t.ok('receiver sees own decline, once only', public.spark_invites_list() -> 'received' -> 0 ->> 'replyKind' = 'decline');
  perform t.as_user(me);
  j2 := (select e from jsonb_array_elements(public.spark_invites_list() -> 'sent') e where e ->> 'id' = i1);
  perform t.ok('a decline is silent: sender view is unchanged', j = j2 and j2 ->> 'status' = 'sent');
  perform t.ok('nothing says declined', public.spark_invites_list()::text !~* 'declin');
  perform t.ok('a decline does not connect', not public.share_targets()::text like '%' || st::text || '%');
  perform t.as_admin();
  update public.spark_invites set expires_at = now() - interval '1 second' where id::text = i1;
  perform t.as_user(me);
  perform t.ok('a declined invite just expires', (select e ->> 'status' from jsonb_array_elements(public.spark_invites_list() -> 'sent') e where e ->> 'id' = i1) = 'expired');

  perform t.as_user(fr);
  i2 := public.spark_invites_list() -> 'received' -> 0 ->> 'id';
  perform t.denied('suggest needs a time', format('select public.spark_respond_invite(%L, ''suggest'')', i2), 'P0001');
  perform t.denied('unknown reply refused', format('select public.spark_respond_invite(%L, ''maybe'')', i2), 'P0001');
  perform public.spark_respond_invite(i2, 'suggest', 'Sat 11 AM');
  perform t.as_user(me);
  perform t.ok('sender sees a suggested time', (select e ->> 'status' = 'suggested' and e ->> 'suggestedTime' = 'Sat 11 AM' from jsonb_array_elements(public.spark_invites_list() -> 'sent') e where e ->> 'id' = i2));
  perform t.as_admin();
  update public.spark_invites set sent_at = now() - interval '49 hours', expires_at = now() - interval '1 hour' where from_id = me and to_id = bl;
  perform t.as_user(bl);
  perform t.ok('an unanswered expired invite leaves the inbox', public.spark_invites_list() -> 'received' = '[]'::jsonb);
  perform t.as_admin();
  select id::text into i3 from public.spark_invites where from_id = me and to_id = bl;
  perform t.as_user(bl);
  perform t.denied('cannot accept after expiry', format('select public.spark_respond_invite(%L, ''accept'')', i3), 'P0001');
  begin
    perform public.spark_respond_invite(i3, 'accept');
    perform t.ok('late accept raises invite_expired (no error)', false);
  exception when others then perform t.ok('late accept raises invite_expired', sqlerrm = 'invite_expired');
  end;
  perform t.as_user(mu);
  perform public.spark_send_invite(st::text, 'Open mic', 'D4 Library', 'Today 5 PM');
  perform t.as_user(st);
  i3 := (select e ->> 'id' from jsonb_array_elements(public.spark_invites_list() -> 'received') e where e ->> 'fromId' = mu::text);
  perform public.spark_respond_invite(i3, 'accept');
  perform t.ok('accepting connects both', public.share_targets()::text like '%' || mu::text || '%');
  perform t.as_admin();
  insert into public.strikes (user_id, reason) values (mu, 'a'), (mu, 'b');
  perform t.as_user(mu);
  perform t.denied('muted student cannot invite', format('select public.spark_send_invite(%L, ''Chai run'', ''D4 Library'', ''Today 5 PM'')', st), 'P0001');
  begin
    perform public.spark_send_invite(st::text, 'Chai run', 'D4 Library', 'Today 5 PM');
    perform t.ok('muted invite raises restricted (no error)', false);
  exception when others then perform t.ok('muted invite raises restricted', sqlerrm = 'restricted');
  end;
  perform t.denied('muted student cannot connect', format('select public.spark_connect(%L)', fr), 'P0001');
  perform t.denied('muted student cannot vote', format('select public.vote_spot_tag(%L, ''Loud'', true)', sp1), 'P0001');
  perform t.as_admin();
  insert into public.strikes (user_id, reason) values (mu, 'c');
  perform t.as_user(mu);
  perform t.ok('banned student is not eligible', public.spark_prefs_get() ->> 'eligible' = 'false' and public.spark_prefs_get() ->> 'discoverOn' = 'false');
  perform t.as_user(me);
  perform t.ok('banned student is not in decks', not public.spark_deck('Friends')::text like '%' || mu::text || '%');

  -- Spots ------------------------------------------------------------------------
  perform t.ok('students read their campus spots only', (select count(*) from public.spots where id in (sp1, sp2, spb)) = 2);
  perform t.ok('tags follow the spot', (select count(*) from public.spot_tags where spot_id in (sp1, spb)) = 2);
  j := public.spot_detail(sp1::text);
  perform t.ok('spot detail', j ->> 'name' = 'D4 Cafe, Hebbal' and j ->> 'meta' like 'Café · 1._ km · open till 11 PM · ₹₹' and j -> 'hereNow' = 'null'::jsonb
    and j -> 'tags' -> 0 = '{"label":"Good wifi","votes":0,"mine":false}'::jsonb and j ->> 'saved' = 'false');
  perform t.denied('other campus spot not found', format('select public.spot_detail(%L)', spb), 'P0001');
  perform t.denied('junk spot id not found', 'select public.spot_detail(''third-wave'')', 'P0001');
  perform public.save_spot(sp1::text, true); perform public.save_spot(sp1::text, true);
  perform public.vote_spot_tag(sp1::text, 'Good wifi', true); perform public.vote_spot_tag(sp1::text, 'Good wifi', true);
  perform t.denied('cannot invent a tag', format('select public.vote_spot_tag(%L, ''Hot people'', true)', sp1), 'P0001');
  perform t.denied('cannot save other campus spot', format('select public.save_spot(%L, true)', spb), 'P0001');
  j := public.spot_detail(sp1::text);
  perform t.ok('one vote per student per tag, saved', j -> 'tags' -> 0 = '{"label":"Good wifi","votes":1,"mine":true}'::jsonb and j ->> 'saved' = 'true');
  perform t.ok('own saves and votes readable', (select count(*) from public.spot_saves) = 1 and (select count(*) from public.spot_tag_votes) = 1);
  perform t.as_user(fr);
  perform t.ok('others cannot read my saves or votes', (select count(*) from public.spot_saves) = 0 and (select count(*) from public.spot_tag_votes) = 0);
  perform t.ok('others see the count, not mine', public.spot_detail(sp1::text) -> 'tags' -> 0 = '{"label":"Good wifi","votes":1,"mine":false}'::jsonb);
  perform t.as_user(nv);
  perform t.denied('unverified cannot vote', format('select public.vote_spot_tag(%L, ''Loud'', true)', sp1), 'P0001');
  perform t.as_user(me);
  perform public.vote_spot_tag(sp1::text, 'Good wifi', false); perform public.save_spot(sp1::text, false);
  perform t.ok('unvote and unsave', public.spot_detail(sp1::text) -> 'tags' -> 0 ->> 'votes' = '0' and public.spot_detail(sp1::text) ->> 'saved' = 'false');

  -- Meetups ----------------------------------------------------------------------
  m1 := public.create_meetup('Chai and Code', sp2::text, now() + interval '3 hours', 2, 'campus', 2, 'D4 secret pod 4');
  mc := public.create_meetup('Clubs only', sp2::text, now() + interval '1 day', 2, 'clubs', 8, 'D4 secret clubs');
  mk := public.create_meetup('Close only', sp2::text, now() + interval '1 day', 2, 'close', 8, 'D4 secret close');
  perform t.denied('ended meetup refused', format('select public.create_meetup(''x'', %L, now() - interval ''5 hours'', 2, ''campus'', 4)', sp2), 'P0001');
  perform t.denied('other campus spot refused for meetup', format('select public.create_meetup(''x'', %L, now() + interval ''1 day'', 2, ''campus'', 4)', spb), 'P0001');
  perform t.denied('bad visibility refused', format('select public.create_meetup(''x'', %L, now() + interval ''1 day'', 2, ''public'', 4)', sp2), 'P0001');
  j := public.meetup_detail(m1::text);
  perform t.ok('host sees the exact spot, 3 hours before', j ->> 'exactSpot' = 'D4 secret pod 4' and j ->> 'isHost' = 'true' and j ->> 'going' = '1' and j ->> 'joinState' = 'approved' and j ->> 'area' = 'D4 Library');
  perform t.ok('who label', j ->> 'who' = 'D4 Alpha students · approval');

  perform t.as_user(fr);
  j := public.meetup_detail(m1::text);
  perform t.ok('not asked: no exact spot', not j ? 'exactSpot' and j ->> 'joinState' = 'none' and j ->> 'chatOpen' = 'false' and j::text not like '%secret%');
  perform t.ok('radar shows area, never the exact spot', public.radar_map()::text not like '%secret%' and public.spot_detail(sp2::text)::text not like '%secret%');
  perform t.ok('radar pins and meetups', (select count(*) from jsonb_array_elements(public.radar_map() -> 'pins') p where p ->> 'kind' = 'meetup') = 3);
  perform t.ok('radar category filter', (select bool_and(p ->> 'category' = 'Food') and count(*) = 1 from jsonb_array_elements(public.radar_map('Food') -> 'pins') p));
  perform t.ok('request is pending', public.request_join_meetup(m1::text) = 'pending' and public.request_join_meetup(m1::text) = 'pending');
  perform t.denied('a guest cannot list requests', format('select public.meetup_join_requests(%L)', m1), 'P0001');
  perform t.denied('a guest cannot approve themselves', format('select public.decide_meetup_join(%L, %L, true)', m1, fr), 'P0001');
  perform t.as_user(me);
  perform t.ok('host sees the request', public.meetup_join_requests(m1::text) -> 0 ->> 'userId' = fr::text);
  perform public.decide_meetup_join(m1::text, fr, true);
  perform t.as_user(fr);
  j := public.meetup_detail(m1::text);
  perform t.ok('approved but more than 1 hour before: no exact spot', j ->> 'joinState' = 'approved' and j ->> 'chatOpen' = 'true' and not j ? 'exactSpot');
  perform t.as_admin();
  update public.meetups set starts_at = now() + interval '61 minutes' where id = m1;
  perform t.as_user(fr);
  perform t.ok('1 minute early: no exact spot', not public.meetup_detail(m1::text) ? 'exactSpot');
  perform t.as_admin();
  update public.meetups set starts_at = now() + interval '60 minutes' where id = m1;
  perform t.as_user(fr);
  perform t.ok('1 hour before: approved person gets the exact spot', public.meetup_detail(m1::text) ->> 'exactSpot' = 'D4 secret pod 4');
  perform t.ok('going includes host and approved', public.meetup_detail(m1::text) ->> 'going' = '2' and public.meetup_detail(m1::text) -> 'goingInitials' -> 0 ->> 'initials' = 'FK');

  perform t.as_user(st);
  perform t.ok('someone else inside the hour gets no exact spot', not public.meetup_detail(m1::text) ? 'exactSpot');
  perform public.request_join_meetup(m1::text);
  perform t.ok('pending inside the hour gets no exact spot', not public.meetup_detail(m1::text) ? 'exactSpot');
  perform t.as_user(me);
  perform t.denied('max people enforced', format('select public.decide_meetup_join(%L, %L, true)', m1, st), 'P0001');
  begin
    perform public.decide_meetup_join(m1::text, st, true);
    perform t.ok('full meetup raises meetup_full (no error)', false);
  exception when others then perform t.ok('full meetup raises meetup_full', sqlerrm = 'meetup_full');
  end;
  perform public.decide_meetup_join(m1::text, st, false);
  perform t.as_user(st);
  perform t.ok('declined is silent and gets nothing', public.meetup_detail(m1::text) ->> 'joinState' = 'pending' and not public.meetup_detail(m1::text) ? 'exactSpot'
    and public.request_join_meetup(m1::text) = 'pending');
  perform t.denied('non-club member cannot see a clubs meetup', format('select public.meetup_detail(%L)', mc), 'P0001');
  perform t.denied('non-connection cannot see a close meetup', format('select public.meetup_detail(%L)', mk), 'P0001');
  perform t.denied('cannot request a hidden meetup', format('select public.request_join_meetup(%L)', mc), 'P0001');
  perform t.ok('hidden meetups are not on radar', public.radar_map()::text not like '%Clubs only%' and public.radar_map()::text not like '%Close only%');
  perform t.as_user(fr);
  perform t.ok('club member and connection see both', public.meetup_detail(mc::text) ->> 'title' = 'Clubs only' and public.meetup_detail(mk::text) ->> 'who' = 'Close connections');
  perform t.as_user(ob);
  perform t.denied('other campus cannot see the meetup', format('select public.meetup_detail(%L)', m1), 'P0001');
  perform t.ok('other campus radar has none of it', public.radar_map()::text not like '%Chai and Code%' and public.radar_map()::text not like '%D4 Library%');
  perform t.as_user(nv);
  perform t.denied('unverified cannot see meetups', format('select public.meetup_detail(%L)', m1), 'P0001');
  perform t.ok('unverified radar lists places only', jsonb_array_length(public.radar_map() -> 'meetups') = 0 and jsonb_array_length(public.radar_map() -> 'pins') = 2);
  perform t.denied('unverified cannot request to join', format('select public.request_join_meetup(%L)', m1), 'P0001');
  perform t.as_admin();
  update public.meetups set starts_at = now() - interval '5 hours' where id = m1;
  perform t.as_user(me);
  perform t.ok('ended meetups leave the radar', public.radar_map()::text not like '%Chai and Code%');
  perform t.as_user(bl);
  begin
    perform public.request_join_meetup(m1::text);
    perform t.ok('cannot ask to join an ended meetup (no error)', false);
  exception when others then perform t.ok('cannot ask to join an ended meetup', sqlerrm = 'meetup_ended');
  end;
  perform t.as_admin();
  update public.meetups set starts_at = now() + interval '30 minutes' where id = m1;
  perform t.as_user(kid);
  begin
    perform public.request_join_meetup(m1::text);
    perform t.ok('under 18 on record cannot ask to join a meetup (no error)', false);
  exception when others then perform t.ok('under 18 on record cannot ask to join a meetup', sqlerrm = 'verify_required');
  end;
  perform t.as_user(nv);
  begin
    perform public.request_join_meetup(m1::text);
    perform t.ok('unverified join raises verify_required (no error)', false);
  exception when others then perform t.ok('unverified join raises verify_required', sqlerrm = 'verify_required');
  end;

  -- Location sharing -------------------------------------------------------------
  perform t.as_admin();
  for r in select * from (values (13.06291, 77.58701, 13.063017, 77.586516), (13.0612, 77.5845, 13.061669, 77.584709),
      (-33.8688, 151.2093, -33.869251, 151.209384), (28.6139, -77.209, 28.61413, -77.209602), (0.0001, -0.0001, 0.000674, -0.000674)) v(a, b, c, d) loop
    perform t.ok('snap matches packages/core at ' || r.a, private.snap_lat(r.a::float8) = r.c::float8 and private.snap_lng(r.a::float8, r.b::float8) = r.d::float8);
  end loop;
  select count(*) into n from (
    select a, b, private.snap_lat(a) sa, private.snap_lng(a, b) sb
    from (select 8 + random() * 29 as a, 68 + random() * 29 as b from generate_series(1, 3000)) p) q
  where private.snap_lat(sa) <> sa or private.snap_lng(sa, sb) <> sb or private.disc_metres(a, b, sa, sb) > 107;
  perform t.ok('snapping is stable and within about 106 m for 3000 points', n = 0);

  perform t.as_user(me);
  perform t.ok('ghost on and nothing shared by default', public.location_sharing() = '{"ghost": true, "active": null, "approx": null}'::jsonb);
  perform t.ok('no position on radar by default', public.radar_map() -> 'you' = 'null'::jsonb);
  perform t.ok('turning ghost off starts no share', public.set_ghost(false) = '{"ghost": false, "active": null, "approx": null}'::jsonb and public.radar_map() -> 'you' = 'null'::jsonb);
  perform public.set_ghost(true);
  perform t.ok('nobody picked', public.start_location_share(array[]::text[], 30, lat0, lng0) ->> 'reason' = 'nobody');
  perform t.ok('strangers cannot be picked', public.start_location_share(array[st::text, ob::text, nv::text, 'squad_hack', me::text], 30, lat0, lng0) ->> 'reason' = 'nobody');
  perform t.ok('45 minutes refused', public.start_location_share(array[fr::text], 45, lat0, lng0) ->> 'reason' = 'bad_duration');
  perform t.denied('no position, no share', format('select public.start_location_share(array[%L], 30, null, null)', fr), 'P0001');
  begin
    perform public.start_location_share(array[fr::text], 30, null, null);
    perform t.ok('missing position raises position_required (no error)', false);
  exception when others then perform t.ok('missing position raises position_required', sqlerrm = 'position_required');
  end;
  perform t.denied('NaN position refused', format('select public.start_location_share(array[%L], 30, ''NaN'', 1)', fr), 'P0001');
  perform t.denied('out of range position refused', format('select public.start_location_share(array[%L], 30, 91, 1)', fr), 'P0001');

  j := public.start_location_share(array[fr::text, fr::text, st::text], 30, lat0, lng0);
  perform t.ok('share starts with the connection only', j ->> 'ok' = 'true' and j -> 'state' -> 'active' -> 'personIds' = jsonb_build_array(fr)
    and j -> 'state' -> 'active' -> 'names' = '["Farah"]'::jsonb and j -> 'state' -> 'active' ->> 'minutesLeft' = '30');
  perform t.ok('returned point is snapped', j -> 'state' -> 'approx' = '{"lat": 13.063017, "lng": 77.586516}'::jsonb and j::text not like '%13.06291%' and j::text not like '%77.58701%');
  perform t.ok('ghost does not block picked people, and hides me from radar', j -> 'state' ->> 'ghost' = 'true' and public.radar_map() -> 'you' = 'null'::jsonb);
  perform public.set_ghost(false);
  perform t.ok('own radar point is the snapped one', public.radar_map() -> 'you' = '{"lat": 13.063017, "lng": 77.586516}'::jsonb);
  perform public.set_ghost(true);
  perform t.ok('owner reads own share', (select count(*) from public.location_shares where owner_id = me) = 1 and (select count(*) from public.location_share_viewers) = 1);

  perform t.as_admin();
  perform t.ok('only the snapped point is stored', (select lat = 13.063017 and lng = 77.586516 from public.location_shares where owner_id = me));
  perform t.denied('even the database owner cannot store an exact point', format('update public.location_shares set lat = %s, lng = %s where owner_id = %L', lat0, lng0, me), '23514');
  perform t.denied('a share cannot be stored for over an hour', format('update public.location_shares set expires_at = now() + interval ''2 hours'' where owner_id = %L', me), '23514');
  perform t.as_service();
  perform t.denied('even the server cannot store an exact point', format('insert into public.location_shares (owner_id, lat, lng, expires_at) values (%L, %s, %s, now() + interval ''15 minutes'')', st, lat0, lng0), '23514');

  perform t.as_user(fr);
  perform t.ok('picked person reads it', (select count(*) from public.location_shares where owner_id = me) = 1);
  j := public.locations_shared_with_me();
  perform t.ok('picked person gets the approximate point', jsonb_array_length(j) = 1 and j -> 0 ->> 'ownerId' = me::text and j -> 0 ->> 'lat' = '13.063017' and j -> 0 ->> 'name' = 'Mia Rao');
  perform t.ok('picked person cannot read the viewer list', (select count(*) from public.location_share_viewers) = 0);
  perform t.ok('picked person state shows nothing of mine', public.location_sharing() -> 'approx' = 'null'::jsonb and public.radar_map() -> 'you' = 'null'::jsonb);
  perform t.denied('picked person cannot change it', format('update public.location_shares set expires_at = now() + interval ''50 minutes'' where owner_id = %L', me), '42501');
  perform public.stop_location_share(); perform public.extend_location_share();
  perform t.ok('their stop does not touch mine', (select count(*) from public.location_shares where owner_id = me) = 1);

  -- bl is a connection but was not picked; st, mu, ob, nv, kid are others
  foreach x in array array[st, bl, nv, ob, kid, mu] loop
    perform t.as_user(x);
    perform t.ok('not picked: no table row ' || right(x::text, 1), not exists (select 1 from public.location_shares where owner_id = me)
      and not exists (select 1 from public.location_share_viewers where owner_id = me));
    perform t.ok('not picked: nothing from functions ' || right(x::text, 1), public.locations_shared_with_me() = '[]'::jsonb
      and public.location_sharing() -> 'approx' = 'null'::jsonb and public.radar_map()::text not like '%13.063017%');
  end loop;
  perform t.as_anon();
  perform t.denied('anon cannot read a live share', 'select * from public.location_shares', '42501');

  perform t.as_user(me);
  j := public.extend_location_share();
  perform t.ok('extend adds 15 minutes', j -> 'active' ->> 'minutesLeft' = '45');
  perform public.extend_location_share(); j := public.extend_location_share(); j := public.extend_location_share();
  perform t.ok('never more than an hour from now', j -> 'active' ->> 'minutesLeft' = '60');

  -- Expiry: correct at read time, no job needed
  perform t.as_admin();
  update public.location_shares set expires_at = now() where owner_id = me;
  perform t.as_user(fr);
  perform t.ok('after expiry the picked person reads nothing', not exists (select 1 from public.location_shares where owner_id = me) and public.locations_shared_with_me() = '[]'::jsonb);
  perform t.as_user(me);
  perform t.ok('an ended share cannot be extended', public.extend_location_share() = '{"ghost": true, "active": null, "approx": null}'::jsonb);
  perform t.ok('an ended share reads as not active', public.location_sharing() -> 'active' = 'null'::jsonb);
  perform t.as_admin();
  perform t.ok('ended share and its viewers are deleted', not exists (select 1 from public.location_shares where owner_id = me) and not exists (select 1 from public.location_share_viewers where owner_id = me));

  perform t.as_user(me);
  perform public.start_location_share(array[fr::text], 15, lat0, lng0);
  perform public.stop_location_share();
  perform t.as_user(fr);
  perform t.ok('after stop nothing is readable', public.locations_shared_with_me() = '[]'::jsonb and (select count(*) from public.location_shares) = 0);
  perform t.as_user(me);
  perform public.start_location_share(array[fr::text, bl::text], 15, lat0, lng0);
  perform public.start_location_share(array[bl::text], 60, lat0, lng0);
  perform t.as_user(fr);
  perform t.ok('a new share replaces the people', public.locations_shared_with_me() = '[]'::jsonb);
  perform t.as_user(bl);
  perform t.ok('newly picked person reads it', jsonb_array_length(public.locations_shared_with_me()) = 1);

  -- Blocking -----------------------------------------------------------------------
  perform t.as_admin();
  insert into public.blocks (blocker_id, blocked_id) values (bl, me);  -- bl blocks me
  perform t.as_user(bl);
  perform t.ok('after a block: no location (blocker side)', public.locations_shared_with_me() = '[]'::jsonb and not exists (select 1 from public.location_shares where owner_id = me));
  perform t.as_user(me);
  perform t.ok('blocked person drops from my share', public.location_sharing() -> 'active' -> 'personIds' = '[]'::jsonb);
  perform t.ok('blocked person cannot be a target', not public.share_targets()::text like '%' || bl::text || '%' and public.start_location_share(array[bl::text], 15, lat0, lng0) ->> 'reason' = 'nobody');
  perform t.denied('cannot invite across a block', format('select public.spark_send_invite(%L, ''Chai run'', ''D4 Library'', ''Today 5 PM'')', bl), 'P0001');
  perform t.ok('being blocked does not change my sent list', (select e ->> 'status' from jsonb_array_elements(public.spark_invites_list() -> 'sent') e join public.profiles p on p.name = e ->> 'toName' where p.user_id = bl) = 'expired');
  perform t.as_admin();
  delete from public.blocks where blocker_id = bl;
  insert into public.blocks (blocker_id, blocked_id) values (me, bl);  -- the other direction
  perform t.as_user(bl);
  perform t.ok('after a block: no location (blocked side)', public.locations_shared_with_me() = '[]'::jsonb and not exists (select 1 from public.location_shares where owner_id = me));
  perform t.ok('blocked person cannot see my meetup', public.radar_map()::text not like '%Chai and Code%');
  perform t.denied('blocked person cannot open my meetup', format('select public.meetup_detail(%L)', m1), 'P0001');
  perform t.ok('blocked person never sees me in decks', not public.spark_deck('Friends')::text like '%' || me::text || '%');
  begin
    perform public.spark_connect(me::text);
    perform t.ok('a block looks like Not found (no error)', false);
  exception when others then perform t.ok('a block looks like Not found', sqlerrm = 'Not found');
  end;
  perform t.denied('blocked person cannot connect', format('select public.spark_connect(%L)', me), 'P0001');
  perform t.as_user(me);
  perform t.ok('invites to someone I blocked disappear', not public.spark_invites_list()::text like '%Bala%');
  perform t.as_admin();
  insert into public.blocks (blocker_id, blocked_id) values (fr, me);
  perform t.as_user(fr);
  perform t.ok('an approved person who blocks the host loses the exact spot', public.radar_map()::text not like '%Chai and Code%');
  perform t.denied('and cannot open the meetup', format('select public.meetup_detail(%L)', m1), 'P0001');
  perform t.ok('received invite from a blocked sender is hidden', public.spark_invites_list() -> 'received' = '[]'::jsonb);

  -- Purge job
  perform t.as_admin();
  update public.location_shares set expires_at = now() - interval '1 minute' where owner_id = me;
  perform t.as_service();
  perform t.ok('purge job deletes finished shares', public.purge_expired_location_shares() >= 1);
  perform t.as_admin();
  perform t.ok('nothing left after purge', not exists (select 1 from public.location_shares where owner_id = me));
  delete from auth.users where id = me;
  perform t.ok('deleting an account removes its discover data', not exists (select 1 from public.meetups where host_id = me)
    and not exists (select 1 from public.spark_invites where from_id = me or to_id = me) and not exists (select 1 from public.spark_actions where user_id = me or target_id = me));
  perform t.finish();
end $$;
