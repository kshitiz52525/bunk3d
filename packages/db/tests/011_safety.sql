do $$
declare
  ca uuid := 'a1000000-0000-0000-0000-0000000001c1';
  cb uuid := 'a1000000-0000-0000-0000-0000000001c2';
  au uuid := 'a1000000-0000-0000-0000-000000000101'; -- author
  r1 uuid := 'a1000000-0000-0000-0000-000000000102';
  r2 uuid := 'a1000000-0000-0000-0000-000000000103';
  r3 uuid := 'a1000000-0000-0000-0000-000000000104';
  pend uuid := 'a1000000-0000-0000-0000-000000000105';
  m1 uuid := 'a1000000-0000-0000-0000-000000000106';
  m2 uuid := 'a1000000-0000-0000-0000-000000000107';
  m3 uuid := 'a1000000-0000-0000-0000-000000000108';
  mx uuid := 'a1000000-0000-0000-0000-000000000109'; -- mod of another campus
  ops uuid := 'a1000000-0000-0000-0000-00000000010f';
  sa jsonb; r jsonb; q jsonb; j jsonb; n int; tbl text;
  p1 uuid; p2 uuid; p3 uuid; p4 uuid; p5 uuid; pm uuid; ph uuid; anon_p uuid; cm uuid;
  k1 uuid; k2 uuid; k3 uuid; k4 uuid; km uuid; kh uuid; ap uuid; sid uuid;
begin
  insert into public.campuses (id, slug, short, name, city, verify_method, status) values
    (ca, 'a1-safe-a', 'A1S', 'A1 Safety A', 'Bengaluru', 'id', 'live'),
    (cb, 'a1-safe-b', 'A1T', 'A1 Safety B', 'Bengaluru', 'id', 'live');
  insert into auth.users (id, aud, role, email)
    select x, 'authenticated', 'authenticated', x::text || '@a1.test' from unnest(array[au, r1, r2, r3, pend, m1, m2, m3, mx]) x;
  insert into auth.users (id, aud, role, email, raw_app_meta_data) values (ops, 'authenticated', 'authenticated', 'a1ops@a1.test', '{"staff": true}');
  insert into public.staff_members (user_id, name, role) values (ops, 'A1 Ops', 'ops');
  update public.users set campus_id = ca, verified_status = 'verified', karma = 48, created_at = now() - interval '120 days' where id in (au, r1, r2, r3, m1, m2, m3);
  update public.users set campus_id = cb, verified_status = 'verified' where id = mx;
  update public.users set campus_id = ca, verified_status = 'pending' where id = pend;
  insert into public.profiles (user_id, campus_id, name, username, degree, dept, year) values
    (au, ca, 'Author Person', 'a1.s.author', 'B.Tech', 'CSE', '3rd yr'), (r1, ca, 'Reader One', 'a1.s.r1', 'B.Tech', 'CSE', '3rd yr'),
    (r2, ca, 'Reader Two', 'a1.s.r2', 'B.Tech', 'CSE', '3rd yr');
  insert into public.campus_mods (user_id, campus_id) values (m1, ca), (m2, ca), (m3, ca), (mx, cb);
  sa := jsonb_build_object('type', 'campus', 'campusId', ca);

  perform t.as_user(au);
  p1 := (public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'a1 first', 'anon', false)) -> 'post' ->> 'id')::uuid;
  p2 := (public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'a1 second', 'anon', true)) -> 'post' ->> 'id')::uuid;
  p3 := (public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'a1 third', 'anon', false)) -> 'post' ->> 'id')::uuid;
  p4 := (public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'a1 fourth', 'anon', false)) -> 'post' ->> 'id')::uuid;
  anon_p := (public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'a1 anon target', 'anon', true)) -> 'post' ->> 'id')::uuid;
  cm := (public.tea_add_comment(anon_p, 'op with name on', false) -> 'comment' ->> 'id')::uuid;
  perform t.as_user(m1);
  pm := (public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Random', 'body', 'a1 mod own post', 'anon', true)) -> 'post' ->> 'id')::uuid;

  -- Reporting ----------------------------------------------------------------------------------------------
  perform t.as_user(r1);
  r := public.safety_report('post', p1::text, 'harassment', 'secret note a1');
  perform t.ok('report', r ->> 'ok' = 'true' and r ->> 'hiddenPendingReview' = 'false' and r ->> 'reportId' is not null);
  perform t.ok('reporting twice returns the same report', public.safety_report('post', p1::text, 'spam') ->> 'reportId' = r ->> 'reportId' and (select count(*) from public.reports) = 1);
  perform t.ok('report carries only the reporter''s campus', (select campus_id = ca from public.reports));
  perform t.denied('unknown reason', format('select public.safety_report(''post'', %L, ''boring'')', p1), 'P0001');
  perform t.denied('unknown kind', 'select public.safety_report(''planet'', ''x'', ''spam'')', 'P0001');
  perform t.denied('cannot report a post that does not exist', 'select public.safety_report(''post'', ''a1000000-0000-0000-0000-00000000dead'', ''spam'')', 'P0001');
  perform t.denied('reports cannot be inserted directly', format('insert into public.reports (reporter_id, target_kind, target_id, reason) values (%L, ''post'', %L, ''spam'')', r1, p2), '42501');
  perform t.as_user(mx);
  perform t.denied('cannot report what you cannot see', format('select public.safety_report(''post'', %L, ''spam'')', p1), 'P0001');
  perform t.as_user(pend);
  perform t.ok('a pending student may report', public.safety_report('post', p1::text, 'hate') ->> 'hiddenPendingReview' = 'false');
  perform t.as_user(r2);
  perform t.ok('two verified and one pending do not hide', public.safety_report('post', p1::text, 'naming') ->> 'hiddenPendingReview' = 'false' and public.tea_post(p1) is not null);
  perform t.as_user(au);
  perform t.ok('the reported student cannot see who reported', (select count(*) from public.reports) = 0);
  perform t.as_user(r3);
  perform t.ok('third verified report hides', public.safety_report('post', p1::text, 'harassment') ->> 'hiddenPendingReview' = 'true');
  perform t.ok('is_hidden says so', public.safety_is_hidden('post', p1::text) and not public.safety_is_hidden('post', p3::text));
  perform t.as_user(m3);
  perform t.ok('hidden from feeds', public.tea_post(p1) is null and public.tea_feed('campus', ca, 'new')::text not like '%a1 first%');
  perform t.as_user(au);
  perform t.ok('the author still sees it as under review', public.tea_post(p1) -> 'post' ->> 'status' = 'under_review');
  perform t.as_user(r1);
  perform public.safety_report('note', 'a1-note-1', 'spam');
  perform t.as_user(r2); perform public.safety_report('note', 'a1-note-1', 'spam');
  perform t.ok('other domains: two reports do not hide', not public.safety_is_hidden('note', 'a1-note-1'));
  perform t.as_user(r3); perform public.safety_report('note', 'a1-note-1', 'spam');
  perform t.ok('other domains: three do', public.safety_is_hidden('note', 'a1-note-1'));

  -- Mod queue access -----------------------------------------------------------------------------------------
  perform t.as_user(r1);
  perform t.ok('a student is not a mod', public.safety_mod_status() = '{"isMod": false, "waiting": 0}');
  perform t.denied('students cannot read the queue', 'select public.safety_mod_queue()', '42501');
  perform t.denied('students cannot vote', 'select public.safety_mod_vote(gen_random_uuid(), ''keep'')', '42501');
  foreach tbl in array array['mod_cases', 'mod_votes'] loop
    perform t.denied('student cannot read ' || tbl, format('select * from public.%I', tbl), '42501');
    perform t.as_user(m1);
    perform t.denied('mod cannot read ' || tbl, format('select * from public.%I', tbl), '42501');
    perform t.denied('mod cannot write ' || tbl, format('delete from public.%I', tbl), '42501');
    perform t.as_anon();
    perform t.denied('anon cannot read ' || tbl, format('select * from public.%I', tbl), '42501');
    perform t.as_user(r1);
  end loop;
  perform t.as_anon();
  perform t.denied('anon cannot report', format('select public.safety_report(''post'', %L, ''spam'')', p1), '42501');
  perform t.denied('anon cannot read reports', 'select * from public.reports', '42501');
  perform t.denied('anon cannot read blocks', 'select * from public.blocks', '42501');
  perform t.denied('anon cannot read the queue', 'select public.safety_mod_queue()', '42501');
  perform t.denied('anon cannot ask for standing', 'select public.safety_my_standing()', '42501');

  perform t.as_user(r1); perform public.safety_report('post', pm::text, 'spam');
  perform t.as_user(r1); perform public.safety_report('post', p3::text, 'spam');
  perform t.as_user(r1); perform public.safety_report('post', p4::text, 'misinfo');
  perform t.as_admin();
  select id into k1 from public.mod_cases where target_id = p1::text;
  select id into km from public.mod_cases where target_id = pm::text;
  select id into k3 from public.mod_cases where target_id = p3::text;
  select id into k4 from public.mod_cases where target_id = p4::text;
  update public.reports set created_at = now() - interval '38 minutes' where case_id = k1;

  perform t.as_user(m1);
  q := public.safety_mod_queue();
  perform t.ok('queue is oldest first', q -> 'items' -> 0 ->> 'id' = k1::text and q ->> 'oldestMinutes' = '38' and q ->> 'modsOn' = '3');
  perform t.ok('a mod never sees their own post', q::text not like '%a1 mod own post%' and (q ->> 'waiting')::int = 4);
  perform t.denied('nor open it', format('select public.safety_mod_case(%L)', km), 'P0001');
  perform t.denied('nor vote on it', format('select public.safety_mod_vote(%L, ''keep'')', km), 'P0001');
  perform t.ok('mods never see authors, reporters or notes', q::text not like '%' || au::text || '%' and q::text not like '%Author Person%' and q::text not like '%' || r1::text || '%' and q::text not like '%secret note%' and q::text not like '%a1.s.%');
  j := public.safety_mod_case(k1);
  perform t.ok('case detail', j ->> 'headline' = 'Harassment · 4 reports' and j ->> 'reportCount' = '4' and j -> 'position' = '{"index": 1, "total": 4}' and j ->> 'authorLabel' = 'A student' and j -> 'rule' ->> 'n' = '03' and j ->> 'context' = '38m · #Random · as students see it' and jsonb_array_length(j -> 'reasons') = 3);
  perform t.ok('case never names anyone', j::text not like '%' || au::text || '%' and j::text not like '%Author%');
  perform t.ok('mod status counts the queue', public.safety_mod_status() = '{"isMod": true, "waiting": 4}');
  perform t.as_user(mx);
  perform t.ok('mods of another campus see nothing', public.safety_mod_queue() ->> 'waiting' = '0');
  perform t.denied('and cannot vote', format('select public.safety_mod_vote(%L, ''remove'')', k1), 'P0001');

  -- Two matching votes remove, with a strike -------------------------------------------------------------------
  perform t.as_user(m1);
  perform t.ok('first vote is pending', public.safety_mod_vote(k1, 'remove') ->> 'outcome' = 'pending');
  perform t.ok('repeating it decides nothing', public.safety_mod_vote(k1, 'remove') ->> 'outcome' = 'pending');
  perform t.ok('my vote shows', public.safety_mod_case(k1) ->> 'myVote' = 'remove' and public.safety_mod_case(k1) -> 'votesSoFar' = '{"keep": 0, "remove": 1}');
  perform t.as_user(m2);
  perform t.ok('second matching vote removes', public.safety_mod_vote(k1, 'remove') ->> 'outcome' = 'removed');
  perform t.denied('a third vote cannot overturn it', format('select public.safety_mod_vote(%L, ''keep'')', k1), 'P0001');
  perform t.as_user(au);
  perform t.ok('author got a strike', (select count(*) from public.strikes where source_id = p1::text and reason = 'harassment') = 1);
  perform t.ok('the post is gone, even for the author', public.tea_post(p1) is null);
  perform t.ok('standing after one strike', public.safety_my_standing() ->> 'action' = 'warning' and public.safety_my_standing() ->> 'canPost' = 'true' and public.safety_my_standing() ->> 'nextExpiryAt' is not null);
  perform t.ok('one active strike locks anonymous posting', public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Rant', 'body', 'x', 'anon', true)) ->> 'reason' = 'anon_locked');
  perform t.ok('author sees a removal notice', exists (select 1 from jsonb_array_elements(public.tea_my_moderation()) x where x ->> 'postId' = p1::text and x ->> 'appeal' = 'available'));
  perform t.denied('students cannot remove their strikes', 'update public.strikes set revoked_at = now()', '42501');

  -- Two keeps restore; later reports start a fresh count ---------------------------------------------------------
  perform t.as_user(m1); perform public.safety_mod_vote(k4, 'keep');
  perform t.as_user(m2);
  perform t.ok('two keeps keep', public.safety_mod_vote(k4, 'keep') ->> 'outcome' = 'kept');
  perform t.as_admin();
  perform t.ok('no strike for a kept post', not exists (select 1 from public.strikes where source_id = p4::text));
  perform t.as_user(r2);
  perform t.ok('a new report after a keep does not hide at once', public.safety_report('post', p4::text, 'spam') ->> 'hiddenPendingReview' = 'false' and public.tea_post(p4) is not null);

  -- Split and escalate go to ops -----------------------------------------------------------------------------
  perform t.as_user(m1); perform public.safety_mod_vote(k3, 'remove');
  perform t.as_user(m2);
  r := public.safety_mod_vote(k3, 'keep');
  perform t.ok('split goes to ops', r ->> 'outcome' = 'escalated' and r ->> 'title' like 'Split vote%');
  perform t.ok('and leaves the mod queue', public.safety_mod_queue()::text not like '%' || k3::text || '%');
  perform t.denied('mods cannot decide ops cases', format('select public.safety_ops_decide_case(%L, true)', k3), '42501');
  perform t.denied('mods cannot list ops cases', 'select * from public.safety_ops_cases()', '42501');
  -- km is m1's own post, so another Mod escalates it.
  perform t.as_user(m2);
  perform t.ok('escalate goes straight to ops', public.safety_mod_vote(km, 'escalate') ->> 'outcome' = 'escalated');
  perform t.as_user(r2);
  perform t.ok('an escalated item stays hidden', public.tea_post(pm) is null);
  perform t.as_user(ops);
  perform t.ok('ops see both cases', (select count(*) from public.safety_ops_cases() where case_id in (k3, km)) = 2);
  perform t.ok('ops list has no authors', (select string_agg(c::text, ' ') from public.safety_ops_cases() c where c.case_id in (k3, km)) not like '%' || au::text || '%');
  perform public.safety_ops_decide_case(k3, true);
  perform public.safety_ops_decide_case(km, false);
  perform t.denied('decided once', format('select public.safety_ops_decide_case(%L, false)', k3), 'P0001');
  perform t.ok('ops decisions are audited', (select count(*) from public.audit_log where target_id in (k3::text, km::text) and action like 'ops.%') = 2);
  perform t.as_user(r2);
  perform t.ok('ops keep brings it back, ops remove does not', public.tea_post(pm) is not null and public.tea_post(p3) is null);

  -- Held posts go to the Mods ------------------------------------------------------------------------------
  perform t.as_user(au);
  perform t.ok('two removals by Mods and ops mute the author', public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Rant', 'body', 'x', 'anon', false)) ->> 'reason' = 'muted');
  perform t.as_user(r1);
  ph := (public.tea_create_post(jsonb_build_object('scope', sa, 'topic', 'Rant', 'body', 'ask @rohit_a1', 'anon', true)) -> 'post' ->> 'id')::uuid;
  perform t.as_admin();
  select id into kh from public.mod_cases where target_id = ph::text;
  perform t.ok('a held post opens an AI case', (select source = 'ai' and state = 'open' and anon from public.mod_cases where id = kh));
  perform t.as_user(m1);
  j := public.safety_mod_case(kh);
  perform t.ok('AI hold in the queue', j ->> 'source' = 'ai' and j ->> 'headline' = 'AI hold · naming someone' and j ->> 'authorLabel' = 'Anonymous' and j -> 'rule' ->> 'n' = '02' and j ->> 'notLiveYet' = 'false');
  perform public.safety_mod_vote(kh, 'keep');
  perform t.as_user(m2); perform public.safety_mod_vote(kh, 'keep');
  perform t.as_user(r2);
  perform t.ok('two keeps publish a held post', public.tea_post(ph) -> 'post' ->> 'status' = 'live');

  -- Appeals ------------------------------------------------------------------------------------------------
  perform t.as_user(au);
  select id into sid from public.strikes where source_id = p1::text;
  perform public.tea_appeal(sid);
  perform t.denied('students cannot decide appeals', 'select * from public.safety_ops_appeals()', '42501');
  perform t.as_user(ops);
  select appeal_id into ap from public.safety_ops_appeals() where target_id = p1::text;
  perform public.safety_ops_decide_appeal(ap, true);
  perform t.denied('an appeal is decided once', format('select public.safety_ops_decide_appeal(%L, false)', ap), 'P0001');
  perform t.as_user(au);
  perform t.ok('restored: post back and strike gone', public.tea_post(p1) -> 'post' ->> 'status' = 'live' and (select revoked_at is not null from public.strikes where id = sid));
  perform t.ok('restored notice', exists (select 1 from jsonb_array_elements(public.tea_my_moderation()) x where x ->> 'id' = sid::text and x ->> 'kind' = 'appeal_decided' and x ->> 'outcome' = 'restored'));
  select id into sid from public.strikes where source_id = p3::text;
  perform public.tea_appeal(sid);
  perform t.as_user(ops);
  select appeal_id into ap from public.safety_ops_appeals() where target_id = p3::text;
  perform public.safety_ops_decide_appeal(ap, false);
  perform t.as_user(au);
  perform t.ok('upheld: stays removed', public.tea_post(p3) is null and exists (select 1 from jsonb_array_elements(public.tea_my_moderation()) x where x ->> 'id' = sid::text and x ->> 'outcome' = 'upheld'));

  -- Standing -----------------------------------------------------------------------------------------------
  perform t.as_admin();
  delete from public.strikes where user_id = r3;
  insert into public.strikes (user_id, reason, created_at, expires_at) values
    (r3, 'old', now() - interval '100 days', now() - interval '10 days'), (r3, 'one', now() - interval '5 days', now() + interval '85 days'),
    (r3, 'two', now() - interval '1 hour', now() + interval '90 days');
  perform t.as_user(r3);
  j := public.safety_my_standing();
  perform t.ok('two active strikes mute for 24 h; the old one expired', j ->> 'activeStrikes' = '2' and j ->> 'action' = 'mute' and j ->> 'canPost' = 'false' and (j ->> 'mutedUntil')::bigint = floor(extract(epoch from now() + interval '23 hours') * 1000)::bigint and j -> 'bannedUntil' = 'null'::jsonb);
  perform t.as_admin(); insert into public.strikes (user_id, reason) values (r3, 'three'); perform t.as_user(r3);
  j := public.safety_my_standing();
  perform t.ok('three ban for 7 days', j ->> 'action' = 'ban' and j ->> 'bannedUntil' is not null and j ->> 'canPost' = 'false');
  perform t.ok('banned cannot vote', public.tea_vote(p4, 1) ->> 'ok' = 'false');
  perform t.as_admin(); insert into public.strikes (user_id, reason) values (r3, 'four'); perform t.as_user(r3);
  perform t.ok('four removes', public.safety_my_standing() ->> 'removed' = 'true');
  perform t.denied('a removed account cannot read the feed', format('select public.tea_feed(''campus'', %L, ''new'')', ca), 'P0001');
  perform t.as_user(r2);
  perform t.ok('you see no one else''s strikes', (select count(*) from public.strikes) = 0 and public.safety_my_standing() ->> 'action' = 'none');

  -- Blocks -------------------------------------------------------------------------------------------------
  perform t.as_user(r1);
  perform public.safety_block_user(au);
  perform public.safety_block_user(au);
  j := public.safety_blocked_users();
  perform t.ok('block lists a name', jsonb_array_length(j) = 1 and j -> 0 ->> 'name' = 'Author Person' and j -> 0 ->> 'initials' = 'AP' and j -> 0 ->> 'id' = au::text);
  perform t.ok('named posts hidden, anonymous ones not', public.tea_post(p4) is null and public.tea_post(p2) is not null);
  perform t.denied('cannot block yourself', format('select public.safety_block_user(%L)', r1), 'P0001');
  perform t.denied('cannot write blocks directly', format('insert into public.blocks values (%L, %L)', r1, r2), '42501');
  perform t.as_user(au);
  perform t.ok('the blocked student cannot tell who blocked them', (select count(*) from public.blocks) = 0 and public.safety_blocked_users() = '[]');
  perform public.safety_unblock_user(au);
  perform t.as_user(r1);
  perform t.ok('only the blocker can unblock', jsonb_array_length(public.safety_blocked_users()) = 1);
  perform public.safety_unblock_user(au);
  perform t.ok('unblock', public.safety_blocked_users() = '[]' and public.tea_post(p4) is not null);

  -- Blocking an anonymous author must not reveal them
  perform public.safety_report('post', anon_p::text, 'harassment', null, true);
  j := public.safety_blocked_users();
  perform t.ok('anonymous block is listed without a name or user id', jsonb_array_length(j) = 1 and j -> 0 ->> 'name' = 'Author of a reported post' and j::text not like '%' || au::text || '%');
  perform t.ok('nothing lands in the readable blocks table', (select count(*) from public.blocks) = 0);
  perform t.denied('anonymous blocks are unreadable', 'select * from public.anon_blocks', '42501');
  perform t.ok('the reported post is hidden from the reporter', public.tea_post(anon_p) is null);
  perform t.ok('their named posts stay, so nothing points at them', public.tea_post(p4) is not null);
  perform public.safety_unblock_user((j -> 0 ->> 'id')::uuid);
  perform t.ok('anonymous unblock', public.safety_blocked_users() = '[]' and public.tea_post(anon_p) is not null);
  perform public.safety_report('comment', cm::text, 'spam', null, true);
  perform t.ok('OP reply on an anon post is blocked as anonymous', (select count(*) from public.blocks) = 0 and public.safety_blocked_users() -> 0 ->> 'name' = 'Author of a reported comment');
  perform public.safety_report('post', p4::text, 'spam', null, true);
  perform t.ok('report with block on a named post blocks the person', exists (select 1 from public.blocks where blocked_id = au));
  perform t.as_user(m1);
  perform t.ok('anonymous cases stay anonymous to mods', public.safety_mod_queue()::text not like '%' || au::text || '%');

  -- A removed comment's notice points at its post
  perform t.as_user(r2);
  cm := (public.tea_add_comment(p4, 'a1 comment to remove', false) -> 'comment' ->> 'id')::uuid;
  perform t.as_user(m1); perform public.safety_report('comment', cm::text, 'hate');
  perform t.as_admin();
  select id into k2 from public.mod_cases where target_id = cm::text;
  perform t.as_user(m1); perform public.safety_mod_vote(k2, 'remove');
  perform t.as_user(m3); perform public.safety_mod_vote(k2, 'remove');
  perform t.as_user(r2);
  perform t.ok('comment removal notice points at the post', exists (select 1 from jsonb_array_elements(public.tea_my_moderation()) x where x ->> 'postId' = p4::text and x ->> 'rule' = 'hate'));
  perform t.ok('the removed comment is gone', public.tea_post(p4)::text not like '%a1 comment to remove%');

  perform t.as_admin();
  delete from auth.users where id in (m1, m2, ops);
  perform t.ok('Mod and ops accounts can still be deleted after deciding', not exists (select 1 from public.users where id in (m1, m2)));

  perform t.finish();
end $$;
