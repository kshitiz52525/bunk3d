do $$
declare
  c uuid := 'c0000000-0000-0000-0000-0000000007f0';
  d uuid := 'c0000000-0000-0000-0000-0000000007f1';
  a uuid := '77000000-0000-0000-0000-000000000001';
  b uuid := '77000000-0000-0000-0000-000000000002';
  x uuid := '77000000-0000-0000-0000-000000000003'; -- other campus
  club uuid := '77000000-0000-0000-0000-0000000000c1';
  subj uuid := '77000000-0000-0000-0000-0000000000d1';
  ev uuid := '77000000-0000-0000-0000-0000000000e1';
  named uuid := '77000000-0000-0000-0000-0000000000a1';
  anon uuid := '77000000-0000-0000-0000-0000000000a2';
  urgent uuid := '77000000-0000-0000-0000-0000000000b1';
  normal uuid := '77000000-0000-0000-0000-0000000000b2';
  j jsonb;
begin
  insert into public.campuses (id, slug, short, name, city, verify_method, status) values
    (c, 'test-you', 'TY', 'Test You', 'Bengaluru', 'id', 'live'), (d, 'test-you2', 'TZ', 'Test You 2', 'Bengaluru', 'id', 'live');
  insert into auth.users (id, aud, role, email) values
    (a, 'authenticated', 'authenticated', 'y1@x.test'), (b, 'authenticated', 'authenticated', 'y2@x.test'), (x, 'authenticated', 'authenticated', 'y3@x.test');
  update public.users set campus_id = c, verified_status = 'verified', onboarding = 'done' where id in (a, b);
  update public.users set campus_id = d, verified_status = 'verified', onboarding = 'done' where id = x;
  insert into public.profiles (user_id, campus_id, name, username, degree, dept, year) values
    (a, c, 'Asha Rao', 'you.asha', 'B.Tech', 'CSE', '3rd'), (b, c, 'Bilal Khan', 'you.bilal', 'B.Tech', 'ECE', '2nd'), (x, d, 'Xan Other', 'you.xan', 'B.Tech', 'ME', '1st');
  insert into public.clubs (id, campus_id, slug, short, name, category) values (club, c, 'quizzers', 'QZ', 'Zebra Quizzers', 'Cultural');
  insert into public.club_members (club_id, user_id) values (club, a);
  insert into public.club_posts (club_id, body, posted_by_name, posted_by_role) values (club, E'Zebra quiz on Friday\nBring a pen.', 'Lead', 'lead');
  insert into public.subjects (id, campus_id, code, name, short, sem, branch) values (subj, c, 'ZB101', 'Zebra studies', 'ZEB', 5, 'CSE');
  insert into public.events (id, campus_id, host_name, title, category, venue, starts_at, ends_at, doors_at, rsvp_by)
    values (ev, c, 'Zebra Quizzers', 'Zebra night', 'Cultural', 'Hall 1', now() + interval '2 days', now() + interval '2 days 2 hours', now() + interval '2 days', now() + interval '1 day');
  insert into public.posts (id, author_id, author_campus_id, campus_id, kind, topic, body) values (named, b, c, c, 'text', 'Random', 'zebra named post');
  insert into public.posts (id, author_id, author_campus_id, campus_id, kind, topic, body, is_anon) values (anon, b, c, c, 'text', 'Rant', 'zebra anon post', true);
  insert into public.official_notices (id, campus_id, title, body, urgent) values (urgent, c, 'Zebra urgent', 'now', true), (normal, c, 'Zebra normal', 'later', false);

  -- Notices
  perform t.as_user(a);
  j := public.you_notices();
  perform t.ok('college notices and joined club posts show', jsonb_array_length(j) = 3);
  perform t.ok('urgent unread is first', j -> 0 ->> 'title' = 'Zebra urgent');
  perform t.ok('unread count matches', public.you_unread_notices() = 3);
  perform public.you_mark_notice_read(urgent);
  perform t.ok('one read', public.you_unread_notices() = 2);
  perform public.you_mark_notice_read(null);
  perform t.ok('all read', public.you_unread_notices() = 0);
  perform t.denied('no direct read marks', format('insert into public.notice_reads (user_id, notice_id) values (%L, %L)', a, normal), '42501');
  perform public.set_follow_notices(false);
  perform t.ok('unfollowing hides ordinary college notices, never urgent ones', jsonb_array_length(public.you_notices()) = 2);
  perform t.as_user(x);
  perform t.ok('another campus sees none of them', jsonb_array_length(public.you_notices()) = 0);
  perform public.you_mark_notice_read(urgent);
  perform t.ok('cannot mark a notice you cannot see', (select count(*) from public.notice_reads) = 0);

  -- Settings
  perform t.as_user(a);
  j := public.you_settings();
  perform t.ok('defaults', (j -> 'notifications' ->> 'replies')::boolean and j ->> 'quietStart' = '22:00' and not j ? 'nothing' and j ->> 'deletionAt' is null);
  j := public.you_update_settings('{"notifications":{"replies":false,"readReceipts":false}}');
  perform t.ok('saved', not (j -> 'notifications' ->> 'replies')::boolean and (j -> 'notifications' ->> 'dms')::boolean and not (j -> 'notifications' ->> 'readReceipts')::boolean);
  perform t.ok('read receipts reach DMs', not public.dm_get_read_receipts());
  j := public.you_set_deletion(true);
  perform t.ok('deletion is 30 days out', (j ->> 'deletionAt')::bigint > (extract(epoch from now() + interval '29 days') * 1000)::bigint);
  perform t.ok('and can be cancelled', public.you_set_deletion(false) ->> 'deletionAt' is null);
  perform t.denied('no direct settings writes', 'update public.user_settings set replies = true', '42501');
  perform t.as_user(b);
  perform t.ok('settings are private', (select count(*) from public.user_settings) = 0);

  -- Own content
  j := public.you_content('posts');
  perform t.ok('own posts include the anonymous one', jsonb_array_length(j) = 2);
  perform t.ok('nothing saved yet', jsonb_array_length(public.you_content('saved')) = 0);
  perform public.tea_toggle_save(named);
  perform t.ok('saved post is listed', public.you_content('saved') -> 0 ->> 'href' = '/post/' || named);
  perform t.denied('unknown tab', 'select public.you_content(''x'')', 'P0001');

  -- Other profile
  perform t.as_user(a);
  j := public.you_profile(b);
  perform t.ok('same campus profile opens', j ->> 'name' = 'Bilal Khan');
  perform t.ok('anonymous posts never appear', jsonb_array_length(j -> 'posts') = 1 and j -> 'posts' -> 0 ->> 'title' = 'zebra named post');
  perform t.ok('no private fields', not (j ?| array['karma', 'phone', 'email', 'dob']));
  perform t.denied('another campus is not found', format('select public.you_profile(%L)', x), 'P0001');
  perform t.ok('own profile', (public.you_profile(a) ->> 'isSelf')::boolean);
  perform public.safety_block_user(b);
  perform t.ok('someone I blocked is an empty card', (public.you_profile(b) ->> 'blocked')::boolean and jsonb_array_length(public.you_profile(b) -> 'posts') = 0);
  perform t.as_user(b);
  perform t.denied('the blocked person gets not found', format('select public.you_profile(%L)', a), 'P0001');
  perform t.as_user(a);
  perform public.safety_unblock_user(b);

  -- Search
  j := public.you_search('zebra');
  perform t.ok('finds the subject, posts, event and club', jsonb_array_length(j -> 'notes') = 1 and jsonb_array_length(j -> 'posts') = 2 and jsonb_array_length(j -> 'events') = 1 and jsonb_array_length(j -> 'clubs') = 1);
  perform t.ok('anonymous hit shows no author', exists (select 1 from jsonb_array_elements(j -> 'posts') e where e ->> 'meta' = 'Anonymous · #Rant'));
  perform t.ok('wildcards are literal', jsonb_array_length(public.you_search('%') -> 'posts') = 0);
  perform t.as_user(x);
  perform t.ok('search stays on your campus', jsonb_array_length(public.you_search('zebra') -> 'posts') = 0);

  perform t.as_anon();
  perform t.denied('anon cannot search', 'select public.you_search(''a'')', '42501');
  perform t.denied('anon cannot read profiles', format('select public.you_profile(%L)', a), '42501');
  perform t.denied('anon cannot read settings', 'select * from public.user_settings', '42501');
  perform t.finish();
end $$;
