do $$
declare
  ca uuid := 'c3000000-0000-0000-0000-00000000000a';  -- wave 3
  cb uuid := 'c3000000-0000-0000-0000-00000000000b';  -- wave 1
  lead_ uuid := 'c3000000-0000-0000-0001-000000000001';
  coord uuid := 'c3000000-0000-0000-0001-000000000002';
  mem uuid := 'c3000000-0000-0000-0001-000000000003';
  stu uuid := 'c3000000-0000-0000-0001-000000000004';
  unv uuid := 'c3000000-0000-0000-0001-000000000005';
  muted uuid := 'c3000000-0000-0000-0001-000000000006';
  outs uuid := 'c3000000-0000-0000-0001-000000000007';  -- other campus, lead of the other club
  ops uuid := 'c3000000-0000-0000-0001-0000000000f1';
  slead uuid := 'c3000000-0000-0000-0001-0000000000f2'; -- console club_lead of the approval club
  cadm uuid := 'c3000000-0000-0000-0001-0000000000f3';  -- college admin
  gdg uuid := 'c3000000-0000-0000-0002-000000000001';
  robo uuid := 'c3000000-0000-0000-0002-000000000002';
  other uuid := 'c3000000-0000-0000-0002-000000000003';
  q1 uuid := 'c3000000-0000-0000-0003-000000000001';
  q2 uuid := 'c3000000-0000-0000-0003-000000000002';
  j jsonb; r text; n int; tid uuid; xtid uuid; tbl text;
begin
  execute 'create function t.err(p text) returns text language plpgsql as $f$ begin execute p; return ''none''; exception when others then return sqlerrm; end $f$';
  execute 'grant execute on function t.err(text) to public';

  insert into public.campuses (id, slug, short, name, city, verify_method, status, wave) values
    (ca, 'c3-test-a', 'C3A', 'C3 Test A', 'Bengaluru', 'id', 'live', 3),
    (cb, 'c3-test-b', 'C3B', 'C3 Test B', 'Bengaluru', 'id', 'live', 1);
  insert into auth.users (id, aud, role, email)
    select u, 'authenticated', 'authenticated', u || '@c3.test' from unnest(array[lead_, coord, mem, stu, unv, muted, outs]) u;
  insert into auth.users (id, aud, role, email, raw_app_meta_data)
    select u, 'authenticated', 'authenticated', u || '@c3.test', '{"staff": true}' from unnest(array[ops, slead, cadm]) u;
  update public.users set campus_id = ca, verified_status = 'verified' where id in (lead_, coord, mem, stu, muted);
  update public.users set campus_id = ca where id = unv;
  update public.users set campus_id = cb, verified_status = 'verified' where id = outs;
  insert into public.profiles (user_id, campus_id, name, username, degree, dept, year)
  select v.u, v.c, v.n, v.un, 'B.Tech', 'CSE', '3rd' from (values
    (lead_, ca, 'Aarav Sharma', 'c3.lead'), (coord, ca, 'Rhea Nair', 'c3.coord'), (mem, ca, 'Kabir Mehta', 'c3.mem'),
    (stu, ca, 'Sana Khan', 'c3.stu'), (unv, ca, 'Uma Verma', 'c3.unv'), (muted, ca, 'Mohit Rao', 'c3.muted'), (outs, cb, 'Omkar Das', 'c3.outs')) v(u, c, n, un);
  insert into public.clubs (id, campus_id, slug, short, name, category, join_mode) values
    (gdg, ca, 'c3-gdg', 'C3G', 'C3 GDG', 'Tech', 'open'),
    (robo, ca, 'c3-robo', 'C3R', 'C3 Robotics', 'Tech', 'approval'),
    (other, cb, 'c3-other', 'C3O', 'C3 Other', 'Tech', 'open');
  insert into public.club_members (club_id, user_id, role, joined_at) values
    (gdg, lead_, 'lead', now() - interval '3 days'), (gdg, coord, 'coordinator', now() - interval '2 days'),
    (gdg, mem, 'member', now() - interval '1 day'), (gdg, muted, 'member', now() - interval '1 day'), (other, outs, 'lead', now());
  insert into public.strikes (user_id, reason) values (muted, 'one'), (muted, 'two');
  insert into public.staff_members (user_id, name, role, club_id, campus_id) values
    (ops, 'C3 Ops', 'ops', null, null), (slead, 'Staff Lead', 'club_lead', robo, ca), (cadm, 'C3 Admin', 'college_admin', null, ca);
  insert into public.quests (id, scope, campus_id, title, rule, xp, target, ends_at) values
    (q1, 'campus', ca, 'C3 meetup', 'Bring 15', 500, 15, now() + interval '2 days'),
    (q2, 'inter_college', null, 'C3 clean-up', 'Photos', 800, null, now() + interval '20 days');

  -- Direct access: every table is closed, apart from the two Realtime tables ------------------
  perform t.as_user(lead_);
  foreach tbl in array array['club_posts', 'club_messages', 'club_channel_reads', 'club_tasks', 'club_task_questions', 'quests', 'quest_entries', 'club_xp'] loop
    perform t.denied('member cannot select ' || tbl, 'select * from public.' || tbl, '42501');
    perform t.denied('member cannot delete ' || tbl, 'delete from public.' || tbl, '42501');
  end loop;
  perform t.denied('no direct channel insert', format('insert into public.club_channels (club_id, slug) values (%L, ''x'')', gdg), '42501');
  perform t.denied('no direct channel update', 'update public.club_channels set admin_only = false', '42501');
  perform t.denied('no direct signal write', format('insert into public.live_signals (user_id, topic) values (%L, ''crew'')', lead_), '42501');
  perform t.denied('no direct membership write', format('update public.club_members set role = ''lead'' where user_id = %L', mem), '42501');
  perform t.denied('students cannot read lifetime earnings', format('select private.lifetime_earned(%L)', mem), '42501');
  perform t.denied('students cannot set quest progress', format('select public.crew_set_quest_progress(%L, %L, 99)', q1, gdg), '42501');
  perform t.as_anon();
  foreach tbl in array array['club_posts', 'club_messages', 'club_channel_reads', 'club_tasks', 'club_task_questions', 'quests', 'quest_entries', 'club_xp', 'club_channels', 'live_signals'] loop
    perform t.denied('anon cannot select ' || tbl, 'select * from public.' || tbl, '42501');
  end loop;
  perform t.denied('anon cannot list clubs', 'select public.crew_list_clubs(''All'')', '42501');
  perform t.denied('anon cannot read a channel', format('select public.crew_get_channel(%L, ''general'')', gdg), '42501');
  perform t.denied('anon cannot post as club', format('select public.crew_admin_post(%L, ''hi'')', gdg), '42501');

  -- Clubs -------------------------------------------------------------------------------------
  perform t.as_user(stu);
  j := public.crew_list_clubs('All');
  perform t.ok('lists campus clubs to discover', jsonb_array_length(j -> 'discover') = 2 and jsonb_array_length(j -> 'mine') = 0);
  perform t.ok('filter by category', jsonb_array_length(public.crew_list_clubs('Sports') -> 'discover') = 0);
  perform t.ok('other campus club is not found', t.err(format('select public.crew_get_club(%L)', other)) = 'Club not found');
  perform t.ok('approval club goes pending', public.crew_join_club(robo) = 'pending');
  perform t.ok('joining twice stays pending', public.crew_join_club(robo) = 'pending');
  perform t.as_user(unv);
  perform t.ok('unverified cannot join', t.err(format('select public.crew_join_club(%L)', gdg)) = 'verify_required');
  perform t.as_user(outs);
  perform t.ok('cannot join across campus', t.err(format('select public.crew_join_club(%L)', gdg)) = 'club_not_found');
  perform t.as_user(lead_);
  j := public.crew_get_club(gdg);
  perform t.ok('club detail', j ->> 'role' = 'lead' and (j ->> 'members')::int = 4 and (j ->> 'adminCount')::int = 2 and j ->> 'state' = 'joined');
  j := public.crew_list_members(gdg);
  perform t.ok('members carry names and roles only', j -> 0 ->> 'role' = 'lead' and not (j -> 0 ? 'phone') and not (j -> 0 ? 'email') and not (j -> 0 ? 'dob'));
  perform t.ok('a club with no events', public.crew_list_events(gdg) = '[]'::jsonb and (public.crew_get_club(gdg) ->> 'eventCount')::int = 0);

  -- Events come from What's Poppin' when it is installed.
  if to_regclass('public.events') is not null then
    perform t.as_admin();
    execute format('insert into public.events (id, campus_id, host_club_id, host_name, title, category, venue, starts_at, ends_at, doors_at, rsvp_by)
      values (%L, %L, %L, ''C3 GDG'', ''C3 Hack Night'', ''Tech'', ''Hall B'', now() + interval ''5 days'', now() + interval ''6 days'', now() + interval ''5 days'', now() + interval ''4 days'')',
      'c3000000-0000-0000-0004-000000000001', ca, gdg);
    perform t.as_user(lead_);
    perform t.ok('club events are listed', public.crew_list_events(gdg) -> 0 ->> 'title' = 'C3 Hack Night' and (public.crew_list_events(gdg) -> 0 ->> 'going')::int = 0);
    perform t.ok('event count', (public.crew_get_club(gdg) ->> 'eventCount')::int = 1);
    perform t.ok('a post can link the club event', public.crew_admin_post(gdg, 'Come along', 'c3000000-0000-0000-0004-000000000001') #>> '{post,event,title}' = 'C3 Hack Night');
    perform t.as_admin();
    delete from public.club_posts where club_id = gdg;
  end if;

  -- Approvals ---------------------------------------------------------------------------------
  perform t.as_user(lead_);
  perform t.denied('admin of another club cannot see approvals', format('select public.crew_admin_list_approvals(%L)', robo), '42501');
  perform t.as_user(cadm);
  perform t.denied('college admin cannot see approvals', format('select public.crew_admin_list_approvals(%L)', robo), '42501');
  perform t.as_user(ops);
  perform t.denied('ops are not club admins', format('select public.crew_admin_list_members(%L)', gdg), '42501');
  perform t.as_user(slead);
  j := public.crew_admin_list_approvals(robo);
  perform t.ok('staff club lead sees the request', jsonb_array_length(j) = 1 and j -> 0 ->> 'name' = 'Sana Khan');
  perform public.crew_admin_decide_approval(robo, stu, true);
  perform t.ok('approved student is a member', (public.crew_admin_list_members(robo) -> 0 ->> 'userId')::uuid = stu);
  perform public.crew_admin_decide_approval(robo, stu, false);
  perform t.ok('deciding again changes nothing', jsonb_array_length(public.crew_admin_list_members(robo)) = 1);
  perform t.denied('staff lead of one club cannot manage another', format('select public.crew_admin_list_members(%L)', gdg), '42501');

  -- Roles -------------------------------------------------------------------------------------
  perform t.as_user(mem);
  perform t.denied('member cannot change roles', format('select public.crew_admin_set_member_role(%L, %L, ''lead'')', gdg, mem), '42501');
  perform t.denied('member cannot remove', format('select public.crew_admin_remove_member(%L, %L)', gdg, coord), '42501');
  perform t.as_user(coord);
  perform t.denied('coordinator cannot change roles', format('select public.crew_admin_set_member_role(%L, %L, ''coordinator'')', gdg, mem), '42501');
  perform t.denied('coordinator cannot remove the lead', format('select public.crew_admin_remove_member(%L, %L)', gdg, lead_), '42501');
  perform t.as_user(lead_);
  perform t.ok('last lead cannot demote themselves', t.err(format('select public.crew_admin_set_member_role(%L, %L, ''member'')', gdg, lead_)) = 'last_lead');
  perform t.ok('last lead cannot be removed', t.err(format('select public.crew_admin_remove_member(%L, %L)', gdg, lead_)) = 'last_lead');
  perform t.ok('role for a non member', t.err(format('select public.crew_admin_set_member_role(%L, %L, ''member'')', gdg, stu)) = 'Member not found');
  perform public.crew_admin_set_member_role(gdg, mem, 'coordinator');
  perform t.ok('lead changes a role', (select x ->> 'role' from jsonb_array_elements(public.crew_admin_list_members(gdg)) x where x ->> 'userId' = mem::text) = 'coordinator');
  perform public.crew_admin_set_member_role(gdg, mem, 'member');

  -- Posts: always named ------------------------------------------------------------------------
  perform t.as_user(lead_);
  j := public.crew_admin_post(gdg, 'Venue is Hall B', 'no-such-event');
  perform t.ok('admin posts with their real name', (j ->> 'ok')::boolean and j #>> '{post,postedBy,name}' = 'Aarav Sharma' and j #>> '{post,postedBy,role}' = 'lead');
  perform t.ok('unknown event is dropped', not (j -> 'post' ? 'event'));
  perform t.ok('empty post', public.crew_admin_post(gdg, '   ') = '{"ok": false, "reason": "empty"}'::jsonb);
  perform t.as_user(mem);
  perform t.ok('member cannot post as the club', public.crew_admin_post(gdg, 'hi') = '{"ok": false, "reason": "not_admin"}'::jsonb);
  perform t.ok('campus reads posts', public.crew_list_posts(gdg) -> 0 #>> '{postedBy,name}' = 'Aarav Sharma');
  perform t.as_user(outs);
  perform t.ok('other campus cannot read posts', t.err(format('select public.crew_list_posts(%L)', gdg)) = 'Club not found');
  perform t.as_user(slead);
  perform t.ok('console staff posts are named too', public.crew_admin_post(robo, 'Build day') #>> '{post,postedBy,name}' = 'Staff Lead');
  perform t.as_admin();
  perform t.denied('a post without a name cannot exist', format('insert into public.club_posts (club_id, body, posted_by_name, posted_by_role) values (%L, ''x'', '''', ''lead'')', gdg), '23514');
  insert into public.blocks (blocker_id, blocked_id) values (stu, lead_);
  perform t.as_user(stu);
  perform t.ok('blocked poster is hidden', public.crew_list_posts(gdg) = '[]'::jsonb);
  perform t.ok('blocked member is hidden from the list', not exists (select 1 from jsonb_array_elements(public.crew_list_members(gdg)) x where x ->> 'userId' = lead_::text));
  perform t.as_admin();
  delete from public.blocks where blocker_id = stu;

  -- Channels and chat --------------------------------------------------------------------------
  perform t.as_user(lead_);
  perform t.ok('every club starts with #general', public.crew_list_channels(gdg) -> 0 ->> 'id' = 'general');
  perform t.ok('channel names are slugged', public.crew_admin_create_channel(gdg, ' Announce Ments! ', true) ->> 'id' = 'announce-ments');
  perform t.ok('duplicate channel', t.err(format('select public.crew_admin_create_channel(%L, ''announce ments'', false)', gdg)) = 'That channel exists');
  perform t.ok('nameless channel', t.err(format('select public.crew_admin_create_channel(%L, ''!!!'', false)', gdg)) = 'Name the channel');
  perform public.crew_admin_pin_message(gdg, 'general', 'Team lock Friday');
  perform t.as_user(mem);
  perform t.denied('member cannot create channels', format('select public.crew_admin_create_channel(%L, ''x'', false)', gdg), '42501');
  perform t.denied('member cannot pin', format('select public.crew_admin_pin_message(%L, ''general'', ''x'')', gdg), '42501');
  j := public.crew_send_channel_message(gdg, 'general', ' hello ');
  perform t.ok('member posts', (j ->> 'ok')::boolean and j #>> '{message,text}' = 'hello' and (j #>> '{message,mine}')::boolean and j #>> '{message,author,role}' = 'member');
  perform t.ok('admin only channel refuses members', public.crew_send_channel_message(gdg, 'announce-ments', 'x') ->> 'reason' = 'admin_only');
  perform t.ok('empty message', public.crew_send_channel_message(gdg, 'general', '  ') ->> 'reason' = 'empty');
  perform t.ok('unknown channel', t.err(format('select public.crew_send_channel_message(%L, ''nope'', ''x'')', gdg)) = 'Channel not found');
  perform t.ok('members can read the channel row', exists (select 1 from public.club_channels where club_id = gdg));
  perform t.as_user(coord);
  perform t.ok('admin posts to admin only channel', (public.crew_send_channel_message(gdg, 'announce-ments', 'Results Sunday') ->> 'ok')::boolean);
  j := public.crew_get_channel(gdg, 'general');
  perform t.ok('channel view', jsonb_array_length(j -> 'messages') = 1 and (j ->> 'canPost')::boolean and (j ->> 'memberCount')::int = 4
    and j #>> '{pinned,by}' = 'ADMIN · AARAV SHARMA' and not (j #>> '{messages,0,mine}')::boolean);
  perform t.as_user(muted);
  perform t.ok('muted member cannot post', public.crew_send_channel_message(gdg, 'general', 'x') ->> 'reason' = 'restricted');
  perform t.ok('muted member can still read', jsonb_array_length(public.crew_get_channel(gdg, 'general') -> 'messages') = 1);
  perform public.crew_set_channel_muted(gdg, true);
  perform t.ok('mute notifications', (public.crew_get_channel(gdg, 'general') ->> 'muted')::boolean);
  perform t.as_user(unv);
  perform t.ok('unverified cannot post', public.crew_send_channel_message(gdg, 'general', 'x') ->> 'reason' = 'unverified');
  perform t.ok('unverified non member reads nothing', public.crew_get_channel(gdg, 'general') -> 'messages' = '[]'::jsonb);
  perform t.as_user(stu);
  j := public.crew_get_channel(gdg, 'general');
  perform t.ok('non member sees no messages or pin', j -> 'messages' = '[]'::jsonb and not (j ? 'pinned') and not (j ->> 'canPost')::boolean);
  perform t.ok('non member cannot post', public.crew_send_channel_message(gdg, 'general', 'x') ->> 'reason' = 'not_member');
  perform t.ok('non member cannot read the channel rows', not exists (select 1 from public.club_channels where club_id = gdg));
  perform t.as_user(cadm);
  perform t.ok('college admin cannot read club chat', not exists (select 1 from public.club_channels where club_id = gdg)
    and t.err(format('select public.crew_get_channel(%L, ''general'')', gdg)) = 'not_authenticated');
  perform t.as_user(ops);
  perform t.ok('ops cannot read club chat', not exists (select 1 from public.club_channels where club_id = gdg)
    and t.err(format('select public.crew_get_channel(%L, ''general'')', gdg)) = 'not_authenticated');
  perform t.as_user(slead);
  perform t.ok('console staff do not read chat messages either', t.err(format('select public.crew_get_channel(%L, ''general'')', robo)) = 'not_authenticated');
  perform t.denied('ops cannot select messages', 'select * from public.club_messages', '42501');
  perform t.as_admin();
  insert into public.blocks (blocker_id, blocked_id) values (coord, mem);
  perform t.as_user(coord);
  perform t.ok('blocked sender is hidden in chat', public.crew_get_channel(gdg, 'general') -> 'messages' = '[]'::jsonb);
  perform t.as_admin();
  delete from public.blocks where blocker_id = coord;

  -- Tasks --------------------------------------------------------------------------------------
  perform t.as_admin();
  perform t.ok('status machine', private.next_task_status('assigned', 'accept') = 'accepted' and private.next_task_status('accepted', 'start') = 'working'
    and private.next_task_status('working', 'submit') = 'review' and private.next_task_status('review', 'approve') = 'approved'
    and private.next_task_status('review', 'request_revision') = 'revision' and private.next_task_status('revision', 'submit') = 'review'
    and private.next_task_status('assigned', 'submit') is null and private.next_task_status('approved', 'submit') is null);
  perform t.ok('lifetime stub is zero', private.lifetime_earned(mem) = 0);
  perform t.as_user(mem);
  perform t.denied('member cannot create tasks', format('select public.crew_admin_create_task(%L, ''x'', %L, now() + interval ''2 days'', ''{}'', ''certificate'')', gdg, mem), '42501');
  perform t.as_user(lead_);
  perform t.ok('assignee must be a member', t.err(format('select public.crew_admin_create_task(%L, ''x'', %L, now() + interval ''2 days'', ''{}'', ''certificate'')', gdg, stu)) = 'Member not found');
  perform t.ok('xp is capped', t.err(format('select public.crew_admin_create_task(%L, ''x'', %L, now() + interval ''2 days'', ''{}'', ''xp'', 100000)', gdg, mem)) = 'invalid_reward');
  perform t.ok('paid needs an amount', t.err(format('select public.crew_admin_create_task(%L, ''x'', %L, now() + interval ''2 days'', ''{}'', ''paid'')', gdg, mem)) = 'invalid_amount');
  j := public.crew_admin_create_task(gdg, 'Help desk', mem, now() + interval '2 days', array['Check in', ' '], 'paid', null, 80000);
  tid := (j ->> 'id')::uuid;
  perform t.ok('paid task, first Rs 1,000 free', j #>> '{reward,takeHome,waivedPaise}' = '80000' and j #>> '{reward,takeHome,takeHomePaise}' = '80000' and j #>> '{reward,takeHome,feeRateBp}' = '250');
  perform t.ok('paid task has a gig id and no actions for the admin', j #>> '{reward,gigId}' is not null and j -> 'allowed' = '[]'::jsonb and jsonb_array_length(j -> 'deliverables') = 1);
  -- Past the waiver: Rs 800 -> Rs 776.40
  perform t.as_admin();
  execute 'create or replace function private.lifetime_earned(uid uuid) returns bigint language sql stable security definer set search_path = '''' as $f$ select 150000::bigint $f$';
  perform t.as_user(lead_);
  j := public.crew_admin_create_task(gdg, 'Expo desk', mem, now() + interval '10 days', '{}', 'paid', null, 80000);
  perform t.ok('Rs 800 club task is Rs 20 + Rs 3.60 GST', j #>> '{reward,takeHome,feePaise}' = '2000' and j #>> '{reward,takeHome,gstPaise}' = '360' and j #>> '{reward,takeHome,takeHomePaise}' = '77640');
  j := public.crew_admin_create_task(gdg, 'Slides', mem, now() + interval '3 days', array['PDF'], 'xp', 80);
  xtid := (j ->> 'id')::uuid;
  perform t.as_user(outs);
  perform t.ok('paid tasks are locked below wave 3', t.err(format('select public.crew_admin_create_task(%L, ''x'', %L, now() + interval ''2 days'', ''{}'', ''paid'', null, 500)', other, outs)) = 'wave_locked');
  perform t.ok('another club admin cannot see the task', t.err(format('select public.crew_get_task(%L)', tid)) = 'Task not found');
  perform t.ok('another club admin cannot review', t.err(format('select public.crew_admin_review_task(%L, ''approve'')', tid)) = 'Task not found');
  perform t.as_user(stu);
  perform t.ok('a stranger cannot see the task', t.err(format('select public.crew_get_task(%L)', tid)) = 'Task not found');
  perform t.ok('a stranger cannot advance it', t.err(format('select public.crew_advance_task(%L, ''accept'')', tid)) = 'Task not found');
  perform t.as_user(coord);
  perform t.ok('club admin reads the task', public.crew_get_task(tid) ->> 'title' = 'Help desk');
  perform t.ok('admin cannot accept for the student', t.err(format('select public.crew_advance_task(%L, ''accept'')', tid)) = 'Task not found');
  perform t.as_user(mem);
  j := public.crew_list_tasks('Open');
  perform t.ok('tasks grouped by due date', j -> 0 ->> 'key' = 'this_week' and j -> 1 ->> 'key' = 'next_week' and jsonb_array_length(j -> 0 -> 'items') = 2);
  perform t.ok('paid filter', jsonb_array_length(public.crew_list_tasks('Paid') -> 0 -> 'items') = 1 and jsonb_array_length(public.crew_list_tasks('Paid')) = 2);
  perform t.ok('open task count', (public.crew_list_clubs('All') ->> 'openTaskCount')::int = 3);
  perform t.ok('cannot skip to submit', t.err(format('select public.crew_advance_task(%L, ''submit'')', tid)) = 'That step is not available for this task.');
  perform t.ok('assignee cannot approve', t.err(format('select public.crew_advance_task(%L, ''approve'')', tid)) = 'That step is not available for this task.');
  perform t.ok('allowed action', public.crew_get_task(xtid) -> 'allowed' = '["accept"]'::jsonb);
  perform public.crew_advance_task(xtid, 'accept');
  perform public.crew_advance_task(xtid, 'start');
  j := public.crew_advance_task(xtid, 'submit', 'x.zip');
  perform t.ok('accept, start, submit', j ->> 'status' = 'review' and j -> 'attachments' = '["x.zip"]'::jsonb);
  perform t.ok('empty question', t.err(format('select public.crew_ask_task_question(%L, ''  '')', xtid)) = 'Write your question first.');
  perform t.ok('question sent', t.err(format('select public.crew_ask_task_question(%L, ''Which size?'')', xtid)) = 'none');
  perform t.ok('assignee cannot review', t.err(format('select public.crew_admin_review_task(%L, ''approve'')', xtid)) = 'Task not found');
  perform t.as_user(coord);
  j := public.crew_admin_review_task(xtid, 'request_revision', 'resize');
  perform t.ok('revision with a note', j ->> 'status' = 'revision' and j #>> '{revisionNote,by}' = 'Rhea Nair' and j #>> '{revisionNote,text}' = 'resize');
  perform t.ok('cannot review outside review', t.err(format('select public.crew_admin_review_task(%L, ''approve'')', xtid)) = 'This task is not in review.');
  perform t.as_user(mem);
  perform t.ok('resubmit clears the note', not (public.crew_advance_task(xtid, 'submit') ? 'revisionNote'));
  perform t.as_user(lead_);
  perform t.ok('approve', public.crew_admin_review_task(xtid, 'approve') ->> 'status' = 'approved');
  perform t.ok('admin task list', jsonb_array_length(public.crew_admin_list_tasks(gdg)) = 3);
  j := public.crew_admin_create_task(gdg, 'Self', lead_, now() + interval '3 days', '{}', 'xp', 50);
  perform public.crew_advance_task((j ->> 'id')::uuid, 'accept');
  perform public.crew_advance_task((j ->> 'id')::uuid, 'start');
  perform public.crew_advance_task((j ->> 'id')::uuid, 'submit');
  perform t.ok('nobody approves their own task', t.err(format('select public.crew_admin_review_task(%L, ''approve'')', j ->> 'id')) = 'own_task');
  perform t.ok('admins see a count of things waiting', (public.crew_get_club(gdg) ->> 'newCount')::int = 1);

  -- Quests and clout ----------------------------------------------------------------------------
  perform t.as_user(unv);
  perform t.ok('unverified cannot enrol', t.err(format('select public.crew_enroll_quest(%L)', q1)) = 'verify_required');
  perform t.as_user(outs);
  perform t.ok('campus quest of another campus is not found', t.err(format('select public.crew_enroll_quest(%L)', q1)) = 'Quest not found');
  perform t.as_user(lead_);
  perform t.ok('enrol', public.crew_enroll_quest(q1));
  j := public.crew_list_quests();
  perform t.ok('active quest', j #>> '{active,id}' = q1::text and j #>> '{active,squadLabel}' = 'Squad: C3 GDG' and (j #>> '{active,target}')::int = 15
    and not exists (select 1 from jsonb_array_elements(j -> 'open') x where x ->> 'id' = q1::text) and j ->> 'note' = 'Quests score clubs, never individual people.');
  perform t.ok('milestone refused below target', not public.crew_submit_quest(q1));
  perform t.denied('only ops decide quests', format('select public.crew_decide_quest(%L, %L, true)', q1, gdg), '42501');
  perform t.as_user(mem);
  perform t.ok('a plain member cannot cancel the club enrolment', t.err(format('select public.crew_enroll_quest(%L)', q1)) = 'forbidden');
  perform t.as_service();
  perform public.crew_set_quest_progress(q1, gdg, 15);
  perform t.as_user(lead_);
  perform t.ok('milestone submitted', public.crew_submit_quest(q1));
  perform t.as_user(ops);
  perform public.crew_decide_quest(q1, gdg, true);
  perform t.as_user(coord);
  j := public.crew_clout_board('campus');
  perform t.ok('clout ranks clubs by xp: 80 task + 500 quest', j -> 'rows' -> 0 ->> 'clubId' = gdg::text and (j -> 'rows' -> 0 ->> 'xp')::int = 580
    and (j -> 'rows' -> 0 ->> 'rank')::int = 1 and (j -> 'rows' -> 0 ->> 'mine')::boolean and jsonb_array_length(j -> 'rows') = 2);
  perform t.ok('clout has no people', not exists (select 1 from jsonb_array_elements(j -> 'rows') x where x ? 'userId' or x ? 'user_id'));
  perform t.ok('inter college board', public.crew_clout_board('inter_college') -> 'rows' @> jsonb_build_array(jsonb_build_object('clubId', gdg)));
  perform t.as_user(stu);
  perform t.ok('enrol then toggle off', public.crew_enroll_quest(q2) and not public.crew_enroll_quest(q2));

  -- Removal, leaving ---------------------------------------------------------------------------
  perform t.as_user(coord);
  perform public.crew_admin_remove_member(gdg, muted);
  perform t.as_user(muted);
  perform t.ok('removed member reads nothing', public.crew_get_channel(gdg, 'general') -> 'messages' = '[]'::jsonb);
  perform t.as_user(mem);
  perform t.ok('member leaves', public.set_club_membership(gdg, false) = 'none');
  select count(*) into n from public.live_signals;
  perform t.ok('signals are readable only by their owner', n = (select count(*) from public.live_signals where user_id = mem));
  perform t.as_admin();
  perform t.ok('every new table has row level security', not exists (
    select 1 from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and not c.relrowsecurity
      and c.relname in ('live_signals', 'club_posts', 'club_channels', 'club_messages', 'club_channel_reads', 'club_tasks', 'club_task_questions', 'quests', 'quest_entries', 'club_xp')));

  perform t.finish();
end $$;
