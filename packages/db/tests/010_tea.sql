do $$
declare
  ca uuid := 'a1000000-0000-0000-0000-0000000000c1';
  cb uuid := 'a1000000-0000-0000-0000-0000000000c2';
  u1 uuid := 'a1000000-0000-0000-0000-000000000001'; -- established author, campus A
  u2 uuid := 'a1000000-0000-0000-0000-000000000002'; -- fresh account, campus A
  u3 uuid := 'a1000000-0000-0000-0000-000000000003'; -- reader, campus A
  u4 uuid := 'a1000000-0000-0000-0000-000000000004'; -- pending, campus A
  u5 uuid := 'a1000000-0000-0000-0000-000000000005'; -- campus B
  com uuid := 'a1000000-0000-0000-0000-0000000000d1';
  sa jsonb; sc jsonb; j jsonb; j2 jsonb; r jsonb; n int; i int; v text;
  p_named uuid; p_anon uuid; p_poll uuid; p_held uuid; p_com uuid; p_photo uuid; p_aphoto uuid; c1 uuid; c2 uuid; sid uuid; o1 uuid; o2 uuid; nid uuid; up text;
  tbl text;
begin
  insert into public.campuses (id, slug, short, name, city, verify_method, status) values
    (ca, 'a1-test-a', 'A1A', 'A1 College A', 'Bengaluru', 'id', 'live'),
    (cb, 'a1-test-b', 'A1B', 'A1 College B', 'Bengaluru', 'id', 'live');
  insert into auth.users (id, aud, role, email)
    select x, 'authenticated', 'authenticated', x::text || '@a1.test' from unnest(array[u1, u2, u3, u4, u5]) x;
  update public.users set campus_id = ca, verified_status = 'verified' where id in (u1, u2, u3);
  update public.users set campus_id = ca, verified_status = 'pending' where id = u4;
  update public.users set campus_id = cb, verified_status = 'verified' where id = u5;
  update public.users set karma = 48, created_at = now() - interval '120 days' where id in (u1, u5);
  insert into public.profiles (user_id, campus_id, name, username, degree, dept, year) values
    (u1, ca, 'Asha Rao', 'a1.asha', 'B.Tech', 'CSE', '3rd yr'), (u2, ca, 'Binu Das', 'a1.binu', 'B.Tech', 'ECE', '1st yr'),
    (u3, ca, 'Chirag Sen', 'a1.chirag', 'B.Tech', 'CSE', '2nd yr'), (u4, ca, 'Dia Paul', 'a1.dia', 'B.Tech', 'CSE', '1st yr'),
    (u5, cb, 'Esha Nair', 'a1.esha', 'B.Des', 'Design', '2nd yr');
  insert into public.communities (id, slug, name, tags) values (com, 'a1-community', 'A1 Placements', array['Interview exp', 'Rant']);
  insert into public.official_notices (campus_id, title, urgent) values (ca, 'A1 urgent notice', true), (cb, 'A1 other campus notice', true);
  insert into public.tea_uploads (path, user_id) values ('p/a1-photo.jpg', u1), ('p/a1-anon.jpg', u1), ('p/a1-story.mp4', u1), ('p/a1-big.mp4', u1), ('p/a1-u3.jpg', u3);
  insert into storage.objects (bucket_id, name, owner, owner_id, metadata) values
    ('tea-media', 'p/a1-photo.jpg', u1, u1::text, '{"size": 1000, "mimetype": "image/jpeg"}'),
    ('tea-media', 'p/a1-anon.jpg', u1, u1::text, '{"size": 1000, "mimetype": "image/jpeg"}'),
    ('tea-media', 'p/a1-story.mp4', u1, u1::text, '{"size": 2000, "mimetype": "video/mp4"}'),
    ('tea-media', 'p/a1-big.mp4', u1, u1::text, '{"size": 60000000, "mimetype": "video/mp4"}'),
    ('tea-media', 'p/a1-u3.jpg', u3, u3::text, '{"size": 1000, "mimetype": "image/jpeg"}');
  sa := jsonb_build_object('type', 'campus', 'campusId', ca);
  sc := jsonb_build_object('type', 'community', 'communityId', com);

  -- Locked tables -------------------------------------------------------------------------------------
  perform t.ok('every public table has row level security', (select count(*) from pg_tables where schemaname = 'public' and not rowsecurity) = 0);
  foreach tbl in array array['posts', 'post_media', 'stories', 'story_seen', 'story_replies', 'close_connections', 'poll_options', 'poll_votes', 'comments',
                             'post_votes', 'comment_votes', 'saves', 'tea_uploads', 'anon_blocks', 'notice_dismissals'] loop
    perform t.as_user(u1);
    perform t.denied('student cannot read ' || tbl, format('select * from public.%I', tbl), '42501');
    perform t.denied('student cannot delete from ' || tbl, format('delete from public.%I', tbl), '42501');
    perform t.as_anon();
    perform t.denied('anon cannot read ' || tbl, format('select * from public.%I', tbl), '42501');
  end loop;
  foreach tbl in array array['communities', 'community_members', 'official_notices', 'appeals'] loop
    perform t.as_anon();
    perform t.denied('anon cannot read ' || tbl, format('select 1 from public.%I', tbl), '42501');
    perform t.as_user(u1);
    perform t.denied('student cannot delete from ' || tbl, format('delete from public.%I', tbl), '42501');
  end loop;
  perform t.ok('a student reads communities', exists (select 1 from public.communities where id = com));
  perform t.ok('notices: own campus only', (select count(*) from public.official_notices where campus_id = ca) = 1 and not exists (select 1 from public.official_notices where campus_id = cb));
  perform t.denied('students cannot write notices', format('insert into public.official_notices (campus_id, title) values (%L, ''x x'')', ca), '42501');
  perform t.denied('students cannot join communities directly', format('insert into public.community_members values (%L, %L)', com, u1), '42501');
  perform t.denied('students cannot insert posts', format('insert into public.posts (author_id, author_campus_id, campus_id, kind, topic) values (%L, %L, %L, ''text'', ''Random'')', u1, ca, ca), '42501');
  perform t.denied('students cannot call karma helper', format('select private.add_karma(%L, 100)', u1), '42501');
  perform t.denied('students cannot call the expiry job', 'select public.tea_expire_stories()', '42501');
  perform t.as_anon();
  perform t.denied('anon cannot call the feed', format('select public.tea_feed(''campus'', %L, ''hot'')', ca), '42501');
  perform t.denied('anon cannot create posts', format('select public.tea_create_post(%L)', '{}'), '42501');

  -- Gates ---------------------------------------------------------------------------------------------
  perform t.as_user(u4);
  r := public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'hi', 'anon', false));
  perform t.ok('pending cannot post', r = '{"ok": false, "reason": "not_verified"}');
  perform t.ok('pending can read the feed', public.tea_feed('campus', ca, 'hot') ? 'posts');
  perform t.ok('pending cannot vote', public.tea_vote(gen_random_uuid(), 1) ->> 'reason' = 'not_verified');
  perform t.ok('pending cannot join a community', public.tea_set_membership(com, true) is null);
  perform t.denied('pending cannot start an upload', 'select public.tea_new_upload(''image/jpeg'')', 'P0001');
  perform t.as_user(u2);
  r := public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'hi', 'anon', true));
  perform t.ok('fresh account: anon locked', r ->> 'reason' = 'anon_locked');
  perform t.ok('fresh account status', public.tea_my_status() ->> 'anonUnlocked' = 'false' and public.tea_my_status() ->> 'canPost' = 'true');
  perform t.as_admin(); update public.users set karma = 20 where id = u2; perform t.as_user(u2);
  perform t.ok('karma alone does not unlock (account too new)', public.tea_my_status() ->> 'anonUnlocked' = 'false');
  perform t.as_admin(); update public.users set created_at = now() - interval '8 days' where id = u2; perform t.as_user(u2);
  perform t.ok('20 karma and 8 days unlocks', public.tea_my_status() ->> 'anonUnlocked' = 'true');
  perform t.as_admin(); update public.users set karma = 19 where id = u2; perform t.as_user(u2);
  perform t.ok('19 karma locks', public.tea_my_status() ->> 'anonUnlocked' = 'false');
  perform t.as_admin(); update public.users set karma = 0, created_at = now() where id = u2;

  -- Validation -----------------------------------------------------------------------------------------
  perform t.as_user(u1);
  perform t.ok('empty post', public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', '  ', 'anon', false)) ->> 'reason' = 'empty');
  perform t.ok('bad poll', public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'q', 'anon', false, 'poll', jsonb_build_object('options', array['a', 'A'], 'endsInHours', 3))) ->> 'reason' = 'bad_poll');
  perform t.ok('anon never goes to a story', public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'x', 'anon', true, 'alsoStory', true)) ->> 'reason' = 'anon_story');
  perform t.ok('community never goes to a story', public.tea_create_post(jsonb_build_object('scope', sc, 'topic', 'Rant', 'body', 'x', 'anon', false, 'alsoStory', true)) ->> 'reason' = 'community_story');
  perform t.ok('story only needs media', public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'x', 'anon', false, 'storyOnly', true)) ->> 'reason' = 'no_destination');
  perform t.ok('11 photos is too many', public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'x', 'anon', false, 'media', (select jsonb_agg('{"kind":"image"}'::jsonb) from generate_series(1, 11)))) ->> 'reason' = 'too_many_photos');
  perform t.ok('story video over 15 s', public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', '', 'anon', false, 'storyOnly', true, 'media', '[{"kind":"video","durationSec":16,"sizeBytes":1}]'::jsonb), true) ->> 'reason' = 'video_too_long');
  perform t.ok('story video over 50 MB', public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', '', 'anon', false, 'storyOnly', true, 'media', '[{"kind":"video","durationSec":5,"sizeBytes":53477376}]'::jsonb), true) ->> 'reason' = 'video_too_big');
  perform t.ok('story video 15 s and 50 MB passes the check', public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', '', 'anon', false, 'storyOnly', true, 'media', '[{"kind":"video","durationSec":15,"sizeBytes":52428800}]'::jsonb), true) = '{"ok": true}');
  perform t.ok('feed video 60 s passes, 61 s fails',
    public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', '', 'anon', false, 'media', '[{"kind":"video","durationSec":60,"sizeBytes":1}]'::jsonb), true) = '{"ok": true}'
    and public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', '', 'anon', false, 'media', '[{"kind":"video","durationSec":61,"sizeBytes":1}]'::jsonb), true) ->> 'reason' = 'video_too_long');
  perform t.ok('a lied-about size is caught from storage', public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', '', 'anon', false, 'media', '[{"kind":"video","durationSec":5,"sizeBytes":1,"path":"p/a1-big.mp4"}]'::jsonb)) ->> 'reason' = 'video_too_big');
  perform t.denied('cannot attach someone else''s upload', format('select public.tea_create_post(%L)', jsonb_build_object('scope', sa, 'topic', 'Random', 'body', '', 'anon', false, 'media', '[{"kind":"image","path":"p/a1-u3.jpg"}]'::jsonb)), 'P0001');
  perform t.denied('an image cannot pose as a video', format('select public.tea_create_post(%L)', jsonb_build_object('scope', sa, 'topic', 'Random', 'body', '', 'anon', false, 'media', '[{"kind":"video","durationSec":5,"path":"p/a1-photo.jpg"}]'::jsonb)), 'P0001');
  perform t.denied('topic must be from the list', format('select public.tea_create_post(%L)', jsonb_build_object('scope', sa, 'topic', 'Gossip', 'body', 'x', 'anon', false)), 'P0001');
  perform t.ok('cannot post to another campus', public.tea_create_post(jsonb_build_object('scope', jsonb_build_object('type', 'campus', 'campusId', cb), 'topic', 'Random', 'body', 'x', 'anon', false)) ->> 'reason' = 'not_verified');
  perform t.ok('cannot post in a community not joined', public.tea_create_post(jsonb_build_object('scope', sc, 'topic', 'Rant', 'body', 'x', 'anon', false)) ->> 'reason' = 'not_verified');

  -- Posting and reading ----------------------------------------------------------------------------------
  r := public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Canteen', 'body', 'a1 named post', 'anon', false));
  p_named := (r -> 'post' ->> 'id')::uuid;
  perform t.ok('named post is live with author details', r ->> 'status' = 'live' and r -> 'post' -> 'author' ->> 'name' = 'Asha Rao' and r -> 'post' -> 'author' ->> 'initials' = 'AR' and r -> 'post' ->> 'mine' = 'true' and r -> 'post' ->> 'kind' = 'text');
  r := public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Rant', 'body', 'a1 anon post', 'anon', true));
  p_anon := (r -> 'post' ->> 'id')::uuid;
  r := public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Canteen', 'body', 'a1 samosa', 'anon', false, 'poll', jsonb_build_object('options', array['Block A', 'Food court'], 'endsInHours', 3)));
  p_poll := (r -> 'post' ->> 'id')::uuid;
  perform t.ok('poll post', r -> 'post' ->> 'kind' = 'poll' and jsonb_array_length(r -> 'post' -> 'poll' -> 'options') = 2 and r -> 'post' -> 'poll' -> 'myChoice' = 'null'::jsonb);
  r := public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'a1 photo', 'anon', false, 'alsoStory', true, 'media', '[{"kind":"image","ratio":0.8,"alt":"a","path":"p/a1-photo.jpg"}]'::jsonb));
  p_photo := (r -> 'post' ->> 'id')::uuid;
  perform t.ok('photo to feed and story', r -> 'post' ->> 'kind' = 'photo' and r ->> 'storyId' is not null);
  perform t.denied('an upload slot is used once', format('select public.tea_create_post(%L)', jsonb_build_object('scope', sa, 'topic', 'Random', 'body', '', 'anon', true, 'media', '[{"kind":"image","path":"p/a1-photo.jpg"}]'::jsonb)), 'P0001');
  r := public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'a1 anon photo', 'anon', true, 'media', '[{"kind":"image","ratio":1,"alt":"IMG_Asha_Rao.JPG","path":"p/a1-anon.jpg"}]'::jsonb));
  p_aphoto := (r -> 'post' ->> 'id')::uuid;
  perform t.ok('anon photo defaults to blurred', r -> 'post' -> 'media' -> 0 ->> 'blurred' = 'true');
  perform t.ok('anon upload does not keep the file name', r -> 'post' -> 'media' -> 0 ->> 'alt' = 'Photo');
  perform t.as_admin();
  perform t.ok('storage forgets who uploaded an anonymous photo', (select owner is null and owner_id is null from storage.objects where bucket_id = 'tea-media' and name = 'p/a1-anon.jpg'));

  -- Anonymity: nothing a reader receives contains the author --------------------------------------------
  perform t.as_user(u3);
  j := public.tea_feed('campus', ca, 'new');
  select x into j2 from jsonb_array_elements(j -> 'posts') x where x ->> 'id' = p_anon::text;
  perform t.ok('anon author is only a label', j2 -> 'author' = '{"anon": true, "label": "Anonymous"}');
  perform t.ok('anon post carries no author id or name', j2::text not like '%' || u1::text || '%' and j2::text not like '%Asha%' and j2 ->> 'mine' = 'false');
  r := public.tea_post(p_aphoto);
  perform t.ok('anon photo detail carries no author id', r::text not like '%' || u1::text || '%' and r -> 'post' -> 'media' -> 0 ->> 'path' = 'p/a1-anon.jpg');
  perform t.ok('official urgent notice of my campus', j -> 'official' ->> 'title' = 'A1 urgent notice');
  perform t.ok('newest first', j -> 'posts' -> 0 ->> 'id' = p_aphoto::text);
  perform t.ok('topic filter', jsonb_array_length(public.tea_feed('campus', ca, 'new', 'Canteen') -> 'posts') = 2);
  perform t.ok('count of new posts', public.tea_count_new('campus', ca, null, 0) = 5 and public.tea_count_new('campus', ca, 'Canteen', 0) = 2);
  perform t.as_user(u5);
  perform t.ok('other campus sees none of it', jsonb_array_length(public.tea_feed('campus', ca, 'new') -> 'posts') = 0 and public.tea_post(p_named) is null);
  perform t.ok('other campus count is zero', public.tea_count_new('campus', ca, null, 0) = 0);

  -- Media access follows the post -------------------------------------------------------------------------
  perform t.as_user(u3);
  perform t.ok('reader sees campus media', (select count(*) from storage.objects where bucket_id = 'tea-media' and name in ('p/a1-photo.jpg', 'p/a1-anon.jpg')) = 2);
  perform t.ok('reader does not see unattached uploads of others', not exists (select 1 from storage.objects where bucket_id = 'tea-media' and name = 'p/a1-story.mp4'));
  perform t.as_user(u5);
  perform t.ok('other campus cannot read the files', not exists (select 1 from storage.objects where bucket_id = 'tea-media' and name like 'p/a1-%'));
  perform t.as_anon();
  perform t.ok('anon cannot read the files', not exists (select 1 from storage.objects where bucket_id = 'tea-media'));
  perform t.as_user(u3);
  up := public.tea_new_upload('image/png');
  perform t.ok('upload path is random and has no user id', up like 'p/%.png' and position(u3::text in up) = 0);
  insert into storage.objects (bucket_id, name) values ('tea-media', up);
  perform t.ok('can upload into own slot', true);
  perform t.denied('cannot upload without a slot', 'insert into storage.objects (bucket_id, name) values (''tea-media'', ''p/a1-free.jpg'')', '42501');
  perform t.denied('cannot upload into another''s slot', 'insert into storage.objects (bucket_id, name) values (''tea-media'', ''p/a1-story.mp4x'')', '42501');
  perform t.denied('only listed file types', 'select public.tea_new_upload(''text/html'')', 'P0001');

  -- Votes, score, karma, collapse -------------------------------------------------------------------------
  perform t.as_user(u3);
  r := public.tea_vote(p_named, 1);
  perform t.ok('upvote', r ->> 'score' = '1' and r ->> 'myVote' = '1');
  r := public.tea_vote(p_named, 1);
  perform t.ok('same vote again clears', r ->> 'score' = '0' and r ->> 'myVote' = '0');
  r := public.tea_vote(p_anon, 1);
  perform t.as_admin();
  perform t.ok('upvote on an anon post still earns karma privately', (select karma = 49 from public.users where id = u1));
  update public.users set karma = 0, karma_debt = 0 where id = u1;
  perform t.as_user(u3);
  perform public.tea_vote(p_anon, 1); -- clear: karma 0, one point owed
  perform public.tea_vote(p_anon, -1);
  perform public.tea_vote(p_anon, -1);
  perform public.tea_vote(p_anon, -1);
  perform public.tea_vote(p_anon, -1);
  perform t.as_admin();
  perform t.ok('vote and unvote cannot mint karma', (select karma = 0 and karma_debt = 1 from public.users where id = u1));
  update public.users set karma = 48, karma_debt = 0 where id = u1;
  perform t.as_user(u1);
  perform public.tea_vote(p_named, 1);
  perform t.as_admin();
  perform t.ok('own vote earns no karma', (select karma = 48 from public.users where id = u1));
  update public.posts set score = -4 where id = p_named;
  perform t.as_user(u3);
  perform t.ok('net -4 is not collapsed', public.tea_post(p_named) -> 'post' ->> 'collapsed' = 'false');
  perform public.tea_vote(p_named, -1);
  perform t.ok('net -5 collapses for everyone', public.tea_post(p_named) -> 'post' ->> 'collapsed' = 'true');
  perform t.as_admin();
  update public.posts set score = 500 where id = p_named;
  perform t.as_user(u3);
  perform t.ok('hot puts the high score first', public.tea_feed('campus', ca, 'hot') -> 'posts' -> 0 ->> 'id' = p_named::text);

  -- Polls ------------------------------------------------------------------------------------------------
  r := public.tea_post(p_poll);
  o1 := (r -> 'post' -> 'poll' -> 'options' -> 0 ->> 'id')::uuid;
  o2 := (r -> 'post' -> 'poll' -> 'options' -> 1 ->> 'id')::uuid;
  r := public.tea_vote_poll(p_poll, o1);
  perform t.ok('poll vote', r -> 'poll' ->> 'total' = '1' and r -> 'poll' ->> 'myChoice' = o1::text);
  r := public.tea_vote_poll(p_poll, o2);
  perform t.ok('one choice only', r -> 'poll' ->> 'total' = '1' and r -> 'poll' ->> 'myChoice' = o1::text);
  perform t.as_admin(); update public.posts set poll_ends_at = now() - interval '1 minute' where id = p_poll;
  perform t.as_user(u2);
  perform t.ok('ended poll', public.tea_vote_poll(p_poll, o1) ->> 'reason' = 'ended');

  -- Comments and anonymous labels -------------------------------------------------------------------------
  perform t.as_user(u3);
  r := public.tea_add_comment(p_anon, 'named reply', false);
  c1 := (r -> 'comment' ->> 'id')::uuid;
  perform t.ok('named comment', r -> 'comment' -> 'author' ->> 'kind' = 'named' and r -> 'comment' -> 'parentId' = 'null'::jsonb);
  perform t.as_admin(); update public.users set karma = 30, created_at = now() - interval '30 days' where id = u3; perform t.as_user(u3);
  r := public.tea_add_comment(p_anon, 'anon reply', true, c1);
  perform t.ok('anon comment is Anon 1', r -> 'comment' -> 'author' = '{"kind": "anon", "label": "Anon 1"}' and r -> 'comment' ->> 'parentId' = c1::text);
  perform t.as_user(u1);
  r := public.tea_add_comment(p_anon, 'author replies with their name on', false);
  perform t.ok('the author on their own anon post is only OP', r -> 'comment' -> 'author' = '{"kind": "op"}');
  r := public.tea_add_comment(p_named, 'author replies anonymously on a named post', true);
  perform t.ok('anon reply on own named post is not tagged OP', r -> 'comment' -> 'author' ->> 'kind' = 'anon');
  perform t.as_user(u2);
  r := public.tea_post(p_anon);
  perform t.ok('readers never get the OP id', r::text not like '%' || u1::text || '%' and (r -> 'post' ->> 'comments') = '3');
  perform t.ok('fresh account cannot comment anonymously', public.tea_add_comment(p_anon, 'x', true) ->> 'reason' = 'anon_locked');
  perform t.ok('empty comment', public.tea_add_comment(p_anon, '  ', false) ->> 'reason' = 'empty');
  r := public.tea_vote_comment(c1, 1);
  perform t.ok('comment vote', r ->> 'score' = '1' and r ->> 'myVote' = '1');
  perform t.as_user(u5);
  perform t.ok('cannot comment across campuses', public.tea_add_comment(p_anon, 'x', false) ->> 'ok' = 'false');
  perform t.ok('cannot vote on a comment across campuses', public.tea_vote_comment(c1, 1) ->> 'ok' = 'false');

  -- Blocks: named content hidden both ways, anonymous content untouched (otherwise blocking reveals authors)
  perform t.as_admin(); insert into public.blocks (blocker_id, blocked_id) values (u2, u1);
  perform t.as_user(u2);
  perform t.ok('blocker no longer sees named posts', public.tea_post(p_named) is null and public.tea_post(p_photo) is null);
  perform t.ok('blocker still sees anonymous posts', public.tea_post(p_anon) is not null);
  perform t.ok('blocker does not see their stories', public.tea_stories()::text not like '%' || u1::text || '%');
  perform t.as_admin(); delete from public.blocks where blocker_id = u2; insert into public.blocks (blocker_id, blocked_id) values (u1, u3);
  perform t.as_user(u3);
  perform t.ok('the blocked person does not see the blocker', public.tea_post(p_named) is null);
  perform t.as_user(u1);
  perform t.ok('blocker does not see their named comments', public.tea_post(p_anon)::text not like '%named reply%' and public.tea_post(p_anon)::text like '%anon reply%');
  perform t.as_admin(); delete from public.blocks where blocker_id = u1;

  -- Saves
  perform t.as_user(u3);
  perform t.ok('save toggles on', public.tea_toggle_save(p_named));
  perform t.ok('saved shows on the post', public.tea_post(p_named) -> 'post' ->> 'saved' = 'true');
  perform t.ok('unsave', not public.tea_toggle_save(p_named));
  perform t.as_user(u5);
  perform t.denied('cannot save a post you cannot see', format('select public.tea_toggle_save(%L)', p_named), 'P0001');

  -- Stories ----------------------------------------------------------------------------------------------
  perform t.as_user(u1);
  r := public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'a1 story clip', 'anon', false, 'storyOnly', true, 'media', '[{"kind":"video","ratio":0.5625,"alt":"v","durationSec":12,"path":"p/a1-story.mp4"}]'::jsonb));
  sid := (r ->> 'storyId')::uuid;
  perform t.ok('story only: no feed post', r -> 'post' = 'null'::jsonb and sid is not null and public.tea_feed('campus', ca, 'new')::text not like '%a1 story clip%');
  perform t.ok('own group first, named Your story', public.tea_stories() -> 0 ->> 'name' = 'Your story' and public.tea_stories() -> 0 ->> 'mine' = 'true');
  perform t.as_user(u3);
  r := public.tea_stories();
  perform t.ok('campus sees the story group by name', r -> 0 ->> 'userId' = u1::text and r -> 0 ->> 'name' = 'Asha Rao' and jsonb_array_length(r -> 0 -> 'items') = 2 and r -> 0 ->> 'seen' = 'false');
  perform t.ok('story media is readable', exists (select 1 from storage.objects where bucket_id = 'tea-media' and name = 'p/a1-story.mp4'));
  perform public.tea_mark_story_seen(u1);
  perform t.ok('seen is per viewer', public.tea_stories() -> 0 ->> 'seen' = 'true');
  perform t.ok('story reply', public.tea_reply_story(sid, 'nice') ->> 'ok' = 'true');
  perform t.denied('someone else''s post cannot go to my story directly', format('insert into public.stories (author_id, campus_id, post_id, media_id) values (%L, %L, %L, %L)', u3, ca, p_photo, gen_random_uuid()), '42501');
  perform t.ok('only your own post goes to your story', public.tea_add_to_story(p_photo) ->> 'reason' = 'not_yours');
  perform t.as_user(u1);
  perform t.ok('anonymous post cannot go to a story', public.tea_add_to_story(p_aphoto) ->> 'reason' = 'anon');
  perform t.ok('own named photo goes to story', public.tea_add_to_story(p_photo) ->> 'ok' = 'true');
  perform t.as_user(u4);
  perform t.ok('pending cannot reply to stories', public.tea_reply_story(sid, 'x') ->> 'reason' = 'not_verified');
  perform t.as_user(u5);
  perform t.ok('other campus sees no stories', public.tea_stories()::text not like '%' || u1::text || '%');
  perform t.as_admin();
  insert into public.poll_options (story_id, position, label) values (sid, 1, 'yes'), (sid, 2, 'no');
  update public.stories set poll_question = 'all-nighter?' where id = sid;
  select id into o1 from public.poll_options where story_id = sid and position = 1;
  perform t.as_user(u3);
  perform t.ok('story poll vote once', public.tea_vote_story_poll(sid, o1) ->> 'ok' = 'true' and public.tea_vote_story_poll(sid, o1) ->> 'ok' = 'false');
  perform t.ok('story poll shows my choice', public.tea_stories()::text like '%all-nighter?%' and public.tea_stories()::text like '%"myChoice": "' || o1::text || '"%');
  perform t.as_admin(); update public.stories set audience = 'close' where id = sid;
  perform t.as_user(u3);
  perform t.ok('close story hidden from others', public.tea_stories()::text not like '%' || sid::text || '%');
  perform t.as_admin(); insert into public.close_connections values (u1, u3); perform t.as_user(u3);
  perform t.ok('close connection sees it', public.tea_stories()::text like '%' || sid::text || '%');
  perform t.as_admin(); update public.stories set expires_at = now() - interval '1 second' where author_id = u1; perform t.as_user(u3);
  perform t.ok('expired stories are gone without any job', public.tea_stories()::text not like '%' || u1::text || '%');
  perform t.ok('expired story media is unreadable', not exists (select 1 from storage.objects where bucket_id = 'tea-media' and name = 'p/a1-story.mp4'));
  perform t.as_admin(); update public.stories set expires_at = now() - interval '8 days' where id = sid; delete from public.story_replies where story_id = sid;
  perform t.as_service();
  perform t.ok('the job removes week-old stories', public.tea_expire_stories() >= 1);

  -- Communities -------------------------------------------------------------------------------------------
  perform t.as_user(u5);
  r := public.tea_set_membership(com, true);
  perform t.ok('join a community across colleges', r ->> 'joined' = 'true' and r ->> 'members' = '1');
  perform t.as_user(u1);
  perform t.ok('non-members get an empty community feed', jsonb_array_length(public.tea_feed('community', com, 'new') -> 'posts') = 0);
  perform public.tea_set_membership(com, true);
  r := public.tea_create_post(jsonb_build_object('scope', sc, 'topic', 'Interview exp', 'body', 'a1 community post', 'anon', false));
  p_com := (r -> 'post' ->> 'id')::uuid;
  perform t.ok('community post shows the college', r -> 'post' ->> 'collegeName' = 'A1 College A');
  perform t.denied('community posts use community tags', format('select public.tea_create_post(%L)', jsonb_build_object('scope', sc, 'topic', 'Canteen', 'body', 'x', 'anon', false)), 'P0001');
  perform t.as_user(u5);
  j := public.tea_feed('community', com, 'new');
  perform t.ok('community feed: only community posts, never campus ones', jsonb_array_length(j -> 'posts') = 1 and j -> 'posts' -> 0 ->> 'id' = p_com::text and j -> 'official' = 'null'::jsonb);
  r := public.tea_communities();
  select x into j2 from jsonb_array_elements(r) x where x ->> 'id' = com::text;
  perform t.ok('community counts are real', j2 ->> 'colleges' = '2' and j2 ->> 'members' = '2' and j2 ->> 'newPosts' = '1' and j2 ->> 'joined' = 'true');
  perform t.as_user(u1);
  perform t.ok('community posts never appear on campus', public.tea_feed('campus', ca, 'new')::text not like '%a1 community post%');
  perform t.as_user(u3);
  perform t.ok('non-members cannot open a community post', public.tea_post(p_com) is null);

  -- Safety check: hold, edit, block with strike, appeal ---------------------------------------------------
  perform t.as_user(u1);
  r := public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Rant', 'body', 'ask @rohit_k', 'anon', true));
  p_held := (r -> 'post' ->> 'id')::uuid;
  perform t.ok('anon post naming someone is held', r ->> 'status' = 'with_mods' and r -> 'post' ->> 'status' = 'with_mods');
  perform t.ok('the author sees it in their feed', public.tea_feed('campus', ca, 'new') -> 'posts' -> 0 ->> 'id' = p_held::text);
  perform t.as_user(u3);
  perform t.ok('nobody else does', public.tea_post(p_held) is null and public.tea_feed('campus', ca, 'new')::text not like '%rohit%');
  perform t.ok('cannot vote on a held post', public.tea_vote(p_held, 1) ->> 'ok' = 'false');
  perform t.ok('cannot edit another''s held post', not public.tea_edit_held_post(p_held, 'fine'));
  perform t.as_user(u1);
  perform t.ok('editing and still naming stays held', public.tea_edit_held_post(p_held, 'that guy Rohit Kumar again') and public.tea_post(p_held) -> 'post' ->> 'status' = 'with_mods');
  perform t.ok('author can edit again', public.tea_edit_held_post(p_held, 'never mind'));
  perform t.ok('editing out the name publishes', public.tea_post(p_held) -> 'post' ->> 'status' = 'live');

  r := public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Rant', 'body', 'kys', 'anon', false));
  nid := (r ->> 'noticeId')::uuid;
  perform t.ok('abuse is removed with strike 1', r ->> 'reason' = 'removed' and r ->> 'rule' = 'abuse' and r ->> 'strike' = '1' and r -> 'mutedUntil' = 'null'::jsonb);
  perform t.ok('removed post is gone even for the author', public.tea_feed('campus', ca, 'new')::text not like '%"body": "kys"%');
  r := public.tea_my_moderation();
  perform t.ok('removal notice with an appeal', r -> 0 ->> 'kind' = 'removed' and r -> 0 ->> 'appeal' = 'available' and r -> 0 ->> 'id' = nid::text);
  perform t.ok('an active strike locks anonymous posting', public.tea_my_status() ->> 'anonUnlocked' = 'false');
  perform t.as_user(u3);
  perform t.ok('others see none of my notices', public.tea_my_moderation() = '[]');
  perform public.tea_appeal(nid);
  perform public.tea_dismiss_notice(nid);
  perform t.ok('cannot appeal for someone else', not exists (select 1 from public.appeals));
  perform t.as_user(u1);
  perform public.tea_appeal(nid);
  perform public.tea_appeal(nid);
  perform t.ok('appeal once', (select count(*) from public.appeals where strike_id = nid) = 1 and public.tea_my_moderation() -> 0 ->> 'appeal' = 'pending');
  perform t.denied('students cannot decide appeals directly', 'update public.appeals set status = ''restored''', '42501');
  r := public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Rant', 'body', 'kys again', 'anon', false));
  perform t.ok('second strike mutes', r ->> 'strike' = '2' and r ->> 'mutedUntil' is not null);
  r := public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Rant', 'body', 'hello', 'anon', false));
  perform t.ok('muted cannot post', r ->> 'reason' = 'muted' and r ->> 'mutedUntil' is not null);
  perform t.ok('muted cannot comment', public.tea_add_comment(p_photo, 'hi', false) ->> 'reason' = 'muted');
  perform t.ok('muted can still vote', public.tea_vote(p_photo, 1) ->> 'ok' = 'true');
  perform t.ok('status shows the mute', public.tea_my_status() ->> 'canPost' = 'false' and public.tea_my_status() ->> 'canVote' = 'true' and public.tea_my_status() ->> 'strikes' = '2');
  perform t.ok('muted notice', exists (select 1 from jsonb_array_elements(public.tea_my_moderation()) x where x ->> 'kind' = 'muted' and x ->> 'strike' = '2'));
  perform public.tea_dismiss_notice(nid);
  perform t.ok('dismissed notice is gone', not exists (select 1 from jsonb_array_elements(public.tea_my_moderation()) x where x ->> 'id' = nid::text));
  perform t.as_admin(); update public.strikes set created_at = now() - interval '25 hours' where user_id = u1; perform t.as_user(u1);
  perform t.ok('mute ends by itself after 24 h', public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Rant', 'body', 'back', 'anon', false)) ->> 'ok' = 'true');

  perform t.finish();
end $$;
