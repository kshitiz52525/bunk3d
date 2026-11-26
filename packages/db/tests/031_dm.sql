do $$
declare
  ca uuid := 'c3100000-0000-0000-0000-00000000000a';
  cb uuid := 'c3100000-0000-0000-0000-00000000000b';
  a uuid := 'c3100000-0000-0000-0001-000000000001';   -- shares a club with b
  b uuid := 'c3100000-0000-0000-0001-000000000002';
  s1 uuid := 'c3100000-0000-0000-0001-000000000003';  -- strangers to a
  s2 uuid := 'c3100000-0000-0000-0001-000000000004';
  unv uuid := 'c3100000-0000-0000-0001-000000000005';
  muted uuid := 'c3100000-0000-0000-0001-000000000006';
  banned uuid := 'c3100000-0000-0000-0001-000000000007';
  far uuid := 'c3100000-0000-0000-0001-000000000008'; -- other campus
  ops uuid := 'c3100000-0000-0000-0001-0000000000f1';
  cadm uuid := 'c3100000-0000-0000-0001-0000000000f2';
  club uuid := 'c3100000-0000-0000-0002-000000000001';
  extra uuid[];
  j jsonb; r text; n int; i int; chat uuid; rq uuid; rq2 uuid; m uuid; sq uuid; sq2 uuid; tok text; poll uuid; oa uuid; ob uuid; tbl text;
  p1 uuid := 'c3100000-0000-0000-0003-000000000001';
  m1 uuid := 'c3100000-0000-0000-0003-000000000002';
begin
  execute 'create function t.err(p text) returns text language plpgsql as $f$ begin execute p; return ''none''; exception when others then return sqlerrm; end $f$';
  execute 'grant execute on function t.err(text) to public';

  insert into public.campuses (id, slug, short, name, city, verify_method, status) values
    (ca, 'c31-test-a', 'C31A', 'C31 Test A', 'Bengaluru', 'id', 'live'), (cb, 'c31-test-b', 'C31B', 'C31 Test B', 'Bengaluru', 'id', 'live');
  select array_agg(('c3100000-0000-0000-0004-0000000000' || lpad(g::text, 2, '0'))::uuid order by g) into extra from generate_series(1, 22) g;
  insert into auth.users (id, aud, role, email)
    select u, 'authenticated', 'authenticated', u || '@c31.test' from unnest(array[a, b, s1, s2, unv, muted, banned, far] || extra) u;
  insert into auth.users (id, aud, role, email, raw_app_meta_data)
    select u, 'authenticated', 'authenticated', u || '@c31.test', '{"staff": true}' from unnest(array[ops, cadm]) u;
  insert into public.staff_members (user_id, name, role, campus_id) values (ops, 'C31 Ops', 'ops_lead', null), (cadm, 'C31 Admin', 'college_admin', ca);
  update public.users set campus_id = ca, verified_status = 'verified' where id = any (array[a, b, s1, s2, muted, banned] || extra);
  update public.users set campus_id = ca where id = unv;
  update public.users set campus_id = cb, verified_status = 'verified' where id = far;
  insert into public.profiles (user_id, campus_id, name, username, degree, dept, year)
  select v.u, v.c, v.n, v.un, 'B.Tech', 'CSE', '3rd' from (values
    (a, ca, 'Aarav Sharma', 'c31.a'), (b, ca, 'Bhavna R.', 'c31.b'), (s1, ca, 'Zed Dev', 'c31.s1'), (s2, ca, 'Zed Neha', 'c31.s2'),
    (unv, ca, 'Zed Unverified', 'c31.unv'), (muted, ca, 'Zed Muted', 'c31.muted'), (banned, ca, 'Zed Banned', 'c31.banned'), (far, cb, 'Zed Faraway', 'c31.far')) v(u, c, n, un);
  insert into public.profiles (user_id, campus_id, name, username, degree, dept, year)
    select u, ca, 'Extra ' || i_, 'c31.x' || i_, 'B.Tech', 'CSE', '1st' from unnest(extra) with ordinality x(u, i_);
  insert into public.clubs (id, campus_id, slug, short, name, category) values (club, ca, 'c31-club', 'C31', 'C31 Club', 'Tech');
  insert into public.club_members (club_id, user_id, role, joined_at) values
    (club, a, 'member', now() - interval '1 day'), (club, b, 'lead', now() - interval '1 day'), (club, muted, 'member', now() - interval '1 day');
  insert into public.strikes (user_id, reason) values (muted, '1'), (muted, '2'), (banned, '1'), (banned, '2'), (banned, '3');

  -- No table is reachable directly by anyone ---------------------------------------------------
  foreach tbl in array array['dm_chats', 'dm_chat_members', 'dm_messages', 'dm_request_log', 'dm_prefs', 'squads', 'squad_members',
                             'squad_messages', 'squad_polls', 'squad_poll_options', 'squad_poll_votes', 'squad_invites'] loop
    perform t.as_admin();
    perform t.ok(tbl || ' has row level security', (select relrowsecurity from pg_class where oid = ('public.' || tbl)::regclass));
    perform t.as_user(a);
    perform t.denied('student cannot select ' || tbl, 'select * from public.' || tbl, '42501');
    perform t.denied('student cannot delete ' || tbl, 'delete from public.' || tbl, '42501');
    perform t.as_user(ops);
    perform t.denied('ops cannot select ' || tbl, 'select * from public.' || tbl, '42501');
    perform t.as_user(cadm);
    perform t.denied('college admin cannot select ' || tbl, 'select * from public.' || tbl, '42501');
    perform t.as_anon();
    perform t.denied('anon cannot select ' || tbl, 'select * from public.' || tbl, '42501');
  end loop;
  perform t.as_anon();
  perform t.denied('anon cannot list chats', 'select public.dm_list_chats()', '42501');
  perform t.denied('anon cannot search', 'select * from public.dm_search_people('''')', '42501');
  perform t.denied('anon cannot share a photo', format('select public.dm_share_photo(%L, %L, %L)', b, p1, m1), '42501');
  perform t.as_user(a);
  perform t.denied('students cannot call the private send', format('select private.dm_send(%L, ''text'', ''x'', null, null, null)', b), '42501');

  -- Search --------------------------------------------------------------------------------------
  select count(*) into n from public.dm_search_people('');
  perform t.ok('empty search: club mates only', n = 2 and (select bool_and(shares_club) from public.dm_search_people('')));
  perform t.ok('search by name, verified campus members only', (select array_agg(name order by name) from public.dm_search_people('zed')) = array['Zed Banned', 'Zed Dev', 'Zed Muted', 'Zed Neha']);
  perform t.ok('initials and club flag', (select initials = 'BR' and shares_club from public.dm_search_people('Bhavna')));
  perform t.ok('wildcards are literal', (select count(*) from public.dm_search_people('%')) = 0);
  perform t.as_user(unv);
  perform t.ok('unverified search returns nothing', (select count(*) from public.dm_search_people('zed')) = 0);

  -- Verified only -------------------------------------------------------------------------------
  perform t.ok('unverified list is locked', (public.dm_list_chats() ->> 'locked')::boolean and public.dm_unread_count() = 0 and public.dm_list_requests() = '[]'::jsonb);
  chat := public.dm_open_chat(a);
  perform t.ok('unverified composer is locked', public.dm_get_chat(chat) ->> 'composer' = 'locked');
  perform t.ok('unverified cannot send', public.dm_send_message(chat, 'hi') ->> 'reason' = 'locked');
  perform t.as_user(a);
  perform t.ok('cannot open a chat across campus', t.err(format('select public.dm_open_chat(%L)', far)) = 'Person not found');
  perform t.ok('cannot chat with yourself', t.err(format('select public.dm_open_chat(%L)', a)) = 'Person not found');
  perform t.ok('cannot send to an unverified student', public.dm_share_photo(unv, p1, m1) ->> 'reason' = 'cannot_send');

  -- Direct chat, unread, receipts ----------------------------------------------------------------
  chat := public.dm_open_chat(b);
  perform t.ok('club mates are direct', public.dm_get_chat(chat) ->> 'composer' = 'direct');
  perform t.ok('same chat both ways', public.dm_open_chat(b) = chat);
  perform t.ok('empty message', public.dm_send_message(chat, '   ') ->> 'reason' = 'empty');
  j := public.dm_send_message(chat, ' hello ');
  perform t.ok('direct send', (j ->> 'ok')::boolean and not (j ->> 'asRequest')::boolean and j #>> '{message,text}' = 'hello' and (j ->> 'chatId')::uuid = chat);
  perform t.as_user(b);
  j := public.dm_list_chats();
  perform t.ok('recipient sees it unread', j #>> '{rows,0,unread}' = '1' and j #>> '{rows,0,lastMessage}' = 'hello' and public.dm_unread_count() = 1);
  j := public.dm_get_chat(chat);
  perform t.ok('reading clears unread', public.dm_unread_count() = 0 and j -> 'messages' -> 0 ->> 'mine' = 'false' and (j ->> 'receiptsVisible')::boolean);
  perform t.ok('no read time on their message', not (j -> 'messages' -> 0 ? 'readAtMs'));
  perform t.as_user(a);
  perform t.ok('sender sees read', public.dm_get_chat(chat) -> 'messages' -> 0 ? 'readAtMs');
  perform t.ok('own preview', public.dm_list_chats() #>> '{rows,0,lastMessage}' = 'You: hello');
  perform public.dm_set_read_receipts(false);
  j := public.dm_get_chat(chat);
  perform t.ok('mine off: cannot see theirs', not (j ->> 'receiptsVisible')::boolean and not (j ->> 'myReceiptsOn')::boolean and not (j -> 'messages' -> 0 ? 'readAtMs') and not public.dm_get_read_receipts());
  perform public.dm_set_read_receipts(true);
  perform public.dm_set_read_receipts(false);
  perform t.as_user(b);
  perform public.dm_send_message(chat, 'reply');
  perform t.ok('their receipts off: I cannot see reads', not (public.dm_get_chat(chat) ->> 'receiptsVisible')::boolean);
  perform t.as_user(a);
  perform public.dm_get_chat(chat);  -- reads b's reply with receipts off
  perform public.dm_set_read_receipts(true);
  perform t.as_admin();
  perform t.ok('no receipt was recorded while off', (select read_at is null from public.dm_messages where chat_id = chat and body = 'reply'));
  perform t.as_user(a);
  perform public.dm_set_chat_muted(chat, true);
  perform t.ok('mute', (public.dm_get_chat(chat) ->> 'muted')::boolean);
  perform t.as_user(s1);
  perform t.ok('a third person cannot read the chat', t.err(format('select public.dm_get_chat(%L)', chat)) = 'Chat not found');
  perform t.ok('a third person cannot send into it', t.err(format('select public.dm_send_message(%L, ''x'')', chat)) = 'Chat not found');
  perform t.ok('a third person cannot block or mute through it', t.err(format('select public.dm_block(%L)', chat)) = 'Chat not found'
    and t.err(format('select public.dm_set_chat_muted(%L, true)', chat)) = 'Chat not found');
  perform t.as_user(ops);
  perform t.ok('ops have no function path either', t.err(format('select public.dm_get_chat(%L)', chat)) = 'not_authenticated');

  -- Message requests -----------------------------------------------------------------------------
  perform t.as_user(a);
  rq := public.dm_open_chat(s1);
  perform t.ok('stranger composer', public.dm_get_chat(rq) ->> 'composer' = 'new_request');
  j := public.dm_send_message(rq, 'hey, a doubt?');
  perform t.ok('first message is a request', (j ->> 'asRequest')::boolean);
  perform t.ok('only one until accepted', public.dm_send_message(rq, 'again') ->> 'reason' = 'request_pending' and public.dm_get_chat(rq) ->> 'composer' = 'request_pending');
  perform t.ok('quota counts it', (public.dm_request_quota() ->> 'sentToday')::int = 1 and (public.dm_request_quota() ->> 'remaining')::int = 19);
  perform t.as_user(s1);
  j := public.dm_list_requests();
  perform t.ok('recipient sees the request', jsonb_array_length(j) = 1 and j -> 0 ->> 'name' = 'Aarav Sharma' and j -> 0 ->> 'preview' = '“hey, a doubt?”' and (j -> 0 ->> 'id')::uuid = rq);
  j := public.dm_list_chats();
  perform t.ok('request is not in the chat list, but counts as unread', jsonb_array_length(j -> 'rows') = 0 and (j ->> 'requestCount')::int = 1 and public.dm_unread_count() = 1);
  perform public.dm_get_chat(rq);
  perform t.as_user(a);
  perform t.ok('opening a pending request leaves no receipt', not (public.dm_get_chat(rq) -> 'messages' -> 0 ? 'readAtMs'));
  perform t.ok('sender cannot accept their own request', t.err(format('select public.dm_accept_request(%L)', rq)) = 'Request not found');
  perform t.as_user(s2);
  perform t.ok('nobody else can accept it', t.err(format('select public.dm_accept_request(%L)', rq)) = 'Request not found');
  perform public.dm_ignore_request(rq);
  perform t.as_user(s1);
  perform t.ok('nor ignore it', jsonb_array_length(public.dm_list_requests()) = 1);
  perform t.ok('accept returns the chat id', public.dm_accept_request(rq) = rq);
  j := public.dm_get_chat(rq);
  perform t.ok('accepted chat is direct and listed', j ->> 'composer' = 'direct' and jsonb_array_length(public.dm_list_chats() -> 'rows') = 1 and public.dm_list_requests() = '[]'::jsonb);
  perform t.as_user(a);
  perform t.ok('sender can write after accept', (public.dm_send_message(rq, 'thanks') ->> 'ok')::boolean);
  rq2 := public.dm_open_chat(s2);
  perform public.dm_send_message(rq2, 'hi!');
  perform t.as_user(s2);
  perform public.dm_ignore_request(rq2);
  perform t.ok('ignored request disappears', public.dm_list_requests() = '[]'::jsonb and jsonb_array_length(public.dm_list_chats() -> 'rows') = 0 and public.dm_unread_count() = 0);
  perform t.as_user(a);
  perform t.ok('the sender is not told', public.dm_get_chat(rq2) ->> 'composer' = 'request_pending'
    and exists (select 1 from jsonb_array_elements(public.dm_list_chats() -> 'rows') x where x ->> 'id' = rq2::text));

  -- 20 requests a day, reset at midnight IST -------------------------------------------------------
  perform t.as_admin();
  perform t.ok('IST day before midnight', private.ist_day_start('2026-11-26 18:29:59+00') = timestamptz '2026-11-25 18:30:00+00');
  perform t.ok('IST day at midnight', private.ist_day_start('2026-11-26 18:30:00+00') = timestamptz '2026-11-26 18:30:00+00');
  insert into public.dm_request_log (sender_id, sent_at) select a, private.ist_day_start(now()) - interval '1 second' from generate_series(1, 30);
  perform t.as_user(a);
  perform t.ok('yesterday does not count', (public.dm_request_quota() ->> 'sentToday')::int = 2);
  for i in 1..18 loop
    perform public.dm_send_message(public.dm_open_chat(extra[i]), 'hi');
  end loop;
  perform t.ok('20 sent', (public.dm_request_quota() ->> 'remaining')::int = 0);
  chat := public.dm_open_chat(extra[19]);
  j := public.dm_send_message(chat, 'hi');
  perform t.ok('21st hits the limit', j ->> 'reason' = 'request_limit' and (j ->> 'resetsAtMs')::bigint > floor(extract(epoch from now()) * 1000)
    and (j ->> 'resetsAtMs')::bigint <= floor(extract(epoch from now() + interval '24 hours') * 1000));
  j := public.dm_get_chat(chat);
  perform t.ok('composer shows the limit', j ->> 'composer' = 'request_limit' and j ? 'limitResetsAtMs');
  perform t.ok('photo to a stranger is limited too', public.dm_share_photo(extra[20], p1, m1) ->> 'reason' = 'request_limit');
  perform t.ok('existing chats are never limited', (public.dm_send_message(public.dm_open_chat(b), 'still works') ->> 'ok')::boolean);

  -- Sharing photos from Tea -----------------------------------------------------------------------
  j := public.dm_share_photo(b, p1, m1);
  perform t.ok('share photo', (j ->> 'ok')::boolean and j #>> '{message,kind}' = 'photo' and j #>> '{message,photo,postId}' = p1::text and j #>> '{message,photo,mediaId}' = m1::text);
  perform t.ok('nothing to share', public.dm_share_photo(b, null, null) ->> 'reason' = 'empty');
  perform t.ok('share to someone on another campus', t.err(format('select public.dm_share_photo(%L, %L, %L)', far, p1, m1)) = 'Person not found');
  perform t.as_user(s2);
  j := public.dm_share_photo(muted, p1, m1);
  perform t.ok('a shared photo to a stranger is a request', (j ->> 'asRequest')::boolean);
  perform t.as_user(muted);
  perform t.ok('photo request preview', public.dm_list_requests() -> 0 ->> 'preview' = 'Sent a photo');

  -- Muted can DM, banned cannot ---------------------------------------------------------------------
  perform t.ok('muted student can still DM', (public.dm_send_message(public.dm_open_chat(a), 'hey') ->> 'ok')::boolean);
  perform t.as_user(banned);
  chat := public.dm_open_chat(a);
  perform t.ok('banned student cannot DM', public.dm_send_message(chat, 'x') ->> 'reason' = 'cannot_send' and public.dm_get_chat(chat) ->> 'composer' = 'cannot_send');

  -- Blocking ------------------------------------------------------------------------------------------
  perform t.as_user(a);
  chat := public.dm_open_chat(b);
  perform public.dm_block(chat);
  perform t.ok('after blocking neither side can send', public.dm_send_message(chat, 'x') ->> 'reason' = 'cannot_send' and public.dm_get_chat(chat) ->> 'composer' = 'cannot_send');
  perform t.ok('blocked people are not searchable', (select count(*) from public.dm_search_people('Bhavna')) = 0);
  perform t.as_user(b);
  perform t.ok('the blocked side cannot send', public.dm_send_message(chat, 'x') ->> 'reason' = 'cannot_send' and public.dm_share_photo(a, p1, m1) ->> 'reason' = 'cannot_send');
  perform t.ok('and cannot find the blocker', (select count(*) from public.dm_search_people('Aarav')) = 0);

  -- Club channels in the DM list -------------------------------------------------------------------
  perform t.as_admin();
  delete from public.blocks where blocker_id = a;
  perform t.as_user(b);
  perform public.crew_send_channel_message(club, 'general', 'team lock Friday');
  perform t.as_user(a);
  select x into j from jsonb_array_elements(public.dm_list_chats() -> 'rows') x where x ->> 'kind' = 'club';
  perform t.ok('club channel row', j ->> 'id' = 'club-' || club || '-general' and j ->> 'channel' = '#general' and j ->> 'lastMessage' = 'Bhavna (admin): team lock Friday' and j ->> 'unread' = '1');
  perform public.crew_get_channel(club, 'general');
  select x into j from jsonb_array_elements(public.dm_list_chats() -> 'rows') x where x ->> 'kind' = 'club';
  perform t.ok('reading the channel clears it', j ->> 'unread' = '0');
  perform t.ok('own signals only', (select count(*) from public.live_signals where user_id <> a) = 0 and (select count(*) from public.live_signals where topic = 'dm') = 1);

  -- Squads --------------------------------------------------------------------------------------------
  perform t.as_user(unv);
  perform t.ok('unverified cannot make a squad', t.err('select public.create_squad(''x'')') = 'verify_required');
  perform t.as_user(a);
  sq := public.create_squad('Hack the Canteen squad', 'hack-canteen', 'Hack the Canteen', timestamptz '2026-11-28 10:00+05:30');
  tok := public.squad_invite(sq);
  perform t.ok('invite token', char_length(tok) = 32);
  perform t.as_user(s1);
  perform t.ok('non member cannot read the squad', t.err(format('select public.dm_get_squad(%L)', sq)) = 'Squad not found');
  perform t.ok('non member cannot send', t.err(format('select public.dm_send_squad_message(%L, ''x'')', sq)) = 'Squad not found');
  perform t.ok('non member cannot invite', t.err(format('select public.squad_invite(%L)', sq)) = 'Squad not found');
  perform t.ok('bad link', t.err('select public.join_squad(''nope'')') = 'invite_invalid');
  perform t.as_user(far);
  perform t.ok('another campus cannot join', t.err(format('select public.join_squad(%L)', tok)) = 'invite_invalid');
  perform t.as_user(unv);
  perform t.ok('unverified cannot join', t.err(format('select public.join_squad(%L)', tok)) = 'verify_required');
  perform t.as_user(s1);
  perform t.ok('join by invite', public.join_squad(tok) = sq);
  j := public.dm_get_squad(sq);
  perform t.ok('squad view', jsonb_array_length(j -> 'members') = 2 and (j -> 'members' -> 0 ->> 'me')::boolean and (j ->> 'max')::int = 8
    and j #>> '{linkedEvent,whenLabel}' = 'Sat 28 Nov' and j -> 'messages' -> 0 ->> 'text' = 'Zed joined via invite link' and (j -> 'messages' -> 0 ->> 'system')::boolean);
  poll := public.create_squad_poll(sq, 'Build night?', array['Thu', 'Fri']);
  select (x ->> 'id')::uuid into oa from jsonb_array_elements(public.dm_get_squad(sq) #> '{poll,options}') x where x ->> 'label' = 'Thu';
  select (x ->> 'id')::uuid into ob from jsonb_array_elements(public.dm_get_squad(sq) #> '{poll,options}') x where x ->> 'label' = 'Fri';
  perform public.dm_vote_squad_poll(sq, poll, oa);
  perform public.dm_vote_squad_poll(sq, poll, ob);
  j := public.dm_get_squad(sq);
  perform t.ok('changing a vote moves it', j #>> '{poll,options,0,votes}' = '0' and j #>> '{poll,options,1,votes}' = '1' and j #>> '{poll,myVote}' = ob::text);
  perform t.ok('unknown option', t.err(format('select public.dm_vote_squad_poll(%L, %L, %L)', sq, poll, p1)) = 'Poll not found');
  perform t.ok('bad poll', t.err(format('select public.create_squad_poll(%L, ''q'', array[''one''])', sq)) = 'invalid_poll');
  perform public.dm_send_squad_message(sq, ' on it ');
  perform public.dm_set_squad_muted(sq, true);
  perform t.ok('squad mute', (public.dm_get_squad(sq) ->> 'muted')::boolean);
  perform t.as_user(a);
  select x into j from jsonb_array_elements(public.dm_list_chats() -> 'rows') x where x ->> 'kind' = 'squad';
  perform t.ok('squad row', j ->> 'tag' = 'SQUAD · 2' and j ->> 'lastMessage' = 'Zed: on it' and j ->> 'unread' = '1' and j ->> 'initials' = 'HTC');
  perform t.as_admin();
  for i in 1..6 loop insert into public.squad_members (squad_id, user_id) values (sq, extra[i]); end loop;
  perform t.as_user(muted);
  perform t.ok('max 8', t.err(format('select public.join_squad(%L)', tok)) = 'squad_full');
  perform t.as_admin();
  delete from public.squad_members where squad_id = sq and user_id = extra[6];
  update public.squad_invites set expires_at = now() - interval '1 second' where token = tok;
  perform t.as_user(muted);
  perform t.ok('invite expires after 24 hours', t.err(format('select public.join_squad(%L)', tok)) = 'invite_invalid');
  perform t.as_user(a);
  tok := public.squad_invite(sq);
  perform t.as_user(muted);
  perform public.join_squad(tok);
  perform public.dm_send_squad_message(sq, 'muted can still chat');
  perform t.ok('muted can message a squad', public.dm_get_squad(sq) -> 'messages' @> '[{"text": "muted can still chat"}]'::jsonb);
  perform t.as_admin();
  insert into public.blocks (blocker_id, blocked_id) values (a, s1);
  perform t.as_user(a);
  perform t.ok('blocked member messages are hidden', not (public.dm_get_squad(sq) -> 'messages' @> '[{"text": "on it"}]'::jsonb));
  perform t.as_user(s1);
  perform public.dm_leave_squad(sq);
  perform t.ok('after leaving it is gone', t.err(format('select public.dm_get_squad(%L)', sq)) = 'Squad not found');
  perform t.as_user(s2);
  sq2 := public.create_squad('Solo');
  perform public.dm_leave_squad(sq2);
  perform t.as_admin();
  perform t.ok('an empty squad is deleted', not exists (select 1 from public.squads where id = sq2));

  perform t.finish();
end $$;
