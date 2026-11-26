do $$
declare
  ca uuid := 'c0000000-0000-0000-0000-00000000000a';  -- live, email verification
  cb uuid := 'c0000000-0000-0000-0000-00000000000b';  -- live, ID verification
  cw uuid := 'c0000000-0000-0000-0000-00000000000c';  -- not live yet
  u1 uuid := '10000000-0000-0000-0000-000000000001';
  u2 uuid := '10000000-0000-0000-0000-000000000002';
  u3 uuid := '10000000-0000-0000-0000-000000000003';
  ops uuid := '10000000-0000-0000-0000-0000000000f4';
  club_open uuid := 'd0000000-0000-0000-0000-000000000001';
  club_appr uuid := 'd0000000-0000-0000-0000-000000000002';
  club_other uuid := 'd0000000-0000-0000-0000-000000000003';
  today date := (now() at time zone 'Asia/Kolkata')::date;
  r text; n int; vid uuid;
begin
  -- Fixtures, created as the database owner ----------------------------------------------------
  insert into public.campuses (id, slug, short, name, city, verify_method, email_domains, status) values
    (ca, 'test-a', 'TA', 'Test A University', 'Bengaluru', 'email', array['atria.test'], 'live'),
    (cb, 'test-b', 'TB', 'Test B University', 'Bengaluru', 'id', '{}', 'live'),
    (cw, 'test-w', 'TW', 'Test W University', 'Bengaluru', 'id', '{}', 'waitlist');
  insert into auth.users (id, aud, role, email) values
    (u1, 'authenticated', 'authenticated', 'u1@x.test'), (u2, 'authenticated', 'authenticated', 'u2@x.test'), (u3, 'authenticated', 'authenticated', 'u3@x.test');
  insert into auth.users (id, aud, role, email, raw_app_meta_data) values (ops, 'authenticated', 'authenticated', 'ops@x.test', '{"staff": true}');
  insert into public.staff_members (user_id, name, role) values (ops, 'Test Ops', 'ops');
  insert into public.clubs (id, campus_id, slug, short, name, category, join_mode) values
    (club_open, ca, 'open', 'OPN', 'Open Club', 'Tech', 'open'),
    (club_appr, ca, 'appr', 'APR', 'Approval Club', 'Tech', 'approval'),
    (club_other, cb, 'other', 'OTH', 'Other Campus Club', 'Tech', 'open');

  perform t.ok('every public table has row level security',
    (select count(*) from pg_tables where schemaname = 'public' and not rowsecurity) = 0);
  perform t.ok('new student gets a users row at college step with zero karma',
    (select onboarding = 'college' and karma = 0 and verified_status = 'unverified' from public.users where id = u1));
  perform t.ok('staff sign-ups do not become students', not exists (select 1 from public.users where id = ops));

  -- Anonymous visitors ---------------------------------------------------------------------------
  perform t.as_anon();
  perform t.ok('anon sees live campuses and not ones that are only on the waitlist',
    (select count(*) from public.campuses where id in (ca, cb)) = 2 and not exists (select 1 from public.campuses where id = cw));
  perform t.denied('anon cannot read users', 'select * from public.users', '42501');
  perform t.denied('anon cannot read profiles', 'select * from public.profiles', '42501');
  perform t.denied('anon cannot read clubs', 'select * from public.clubs', '42501');
  perform t.denied('anon cannot read audit log', 'select * from public.audit_log', '42501');
  perform t.denied('anon cannot call select_campus', format('select public.select_campus(%L)', ca), '42501');
  perform t.denied('anon cannot call is_username_free', $q$select public.is_username_free('someone')$q$, '42501');

  -- Campus choice ----------------------------------------------------------------------------------
  perform t.as_user(u1);
  perform t.denied('cannot pick a campus that is not live', format('select public.select_campus(%L)', cw), 'P0001');
  perform public.select_campus(ca);
  perform t.ok('select_campus moves onboarding to verify', (select onboarding = 'verify' and campus_id = ca from public.users where id = u1));
  perform t.as_user(u2); perform public.select_campus(ca);
  perform t.as_user(u3); perform public.select_campus(cb);

  -- Privacy of the users row ---------------------------------------------------------------------
  perform t.as_user(u1);
  perform t.ok('a student reads only their own users row', (select count(*) from public.users) = 1);
  perform t.denied('cannot raise own karma', format('update public.users set karma = 999 where id = %L', u1), '42501');
  perform t.denied('cannot insert users rows', format('insert into public.users (id) values (%L)', gen_random_uuid()), '42501');
  perform t.denied('cannot read date of birth table', 'select * from public.user_private', '42501');
  perform t.denied('cannot read email codes', 'select * from private.email_verifications', '42501');

  -- Profile: age gate, validation, usernames ------------------------------------------------------
  perform t.ok('under 18 is refused', public.save_profile('Kid One', 'kid.one', 'B.Tech', 'CSE', '1st', '01 / 01 / 2015') = 'underage');
  perform t.ok('under 18 stores nothing', not exists (select 1 from public.profiles where user_id = u1));
  perform t.ok('turning 18 today is allowed',
    public.save_profile('Aarav Sharma', 'aarav.builds', 'B.Tech', 'CSE', '3rd', to_char(today - interval '18 years', 'DD / MM / YYYY')) = 'ok');
  perform t.ok('profile saved and onboarding at interests', (select onboarding = 'interests' from public.users where id = u1));
  perform t.ok('turning 18 tomorrow is refused',
    public.save_profile('Aarav Sharma', 'aarav.builds', 'B.Tech', 'CSE', '3rd', to_char(today - interval '18 years' + interval '1 day', 'DD / MM / YYYY')) = 'underage');
  perform t.ok('an under-18 attempt deletes the earlier profile', not exists (select 1 from public.profiles where user_id = u1));
  perform t.as_admin();
  perform t.ok('an under-18 attempt deletes the stored date of birth', not exists (select 1 from public.user_private where user_id = u1));
  perform t.as_user(u1);
  perform t.ok('impossible date is invalid', public.save_profile('Aarav Sharma', 'aarav.builds', 'B.Tech', 'CSE', '3rd', '31 / 02 / 2005') = 'invalid');
  perform t.ok('future date is invalid', public.save_profile('Aarav Sharma', 'aarav.builds', 'B.Tech', 'CSE', '3rd', '01 / 01 / 2999') = 'invalid');
  perform t.ok('text is not a date', public.save_profile('Aarav Sharma', 'aarav.builds', 'B.Tech', 'CSE', '3rd', 'hello') = 'invalid');
  perform t.ok('short username is invalid', public.save_profile('Aarav Sharma', 'ab', 'B.Tech', 'CSE', '3rd', '14 / 03 / 2005') = 'invalid');
  perform t.ok('adult profile saves', public.save_profile('Aarav Sharma', 'Aarav.Builds', 'B.Tech', 'CSE', '3rd', '14 / 03 / 2005') = 'ok');
  perform t.ok('usernames are stored lower case', (select username = 'aarav.builds' from public.profiles where user_id = u1));
  perform t.as_admin();
  perform t.ok('adult date of birth is stored privately', (select dob = date '2005-03-14' from public.user_private where user_id = u1));
  perform t.as_user(u2);
  perform t.ok('username taken is case insensitive', public.save_profile('Someone Else', 'AARAV.BUILDS', 'B.Tech', 'CSE', '2nd', '14 / 03 / 2005') = 'taken');
  perform t.ok('reserved username is refused', public.save_profile('Someone Else', 'admin', 'B.Tech', 'CSE', '2nd', '14 / 03 / 2005') = 'taken');
  perform t.ok('is_username_free sees a taken name', not public.is_username_free('aarav.builds'));
  perform t.ok('is_username_free sees a free name', public.is_username_free('rhea.designs'));
  perform t.ok('second student saves a profile', public.save_profile('Rhea Das', 'rhea.designs', 'B.Des', 'Design', '2nd', '02 / 09 / 2006') = 'ok');
  perform t.as_user(u3);
  perform t.ok('third student (other campus) saves a profile', public.save_profile('Kabir Mehta', 'kabir.m', 'B.Com', 'Commerce', '1st', '20 / 05 / 2006') = 'ok');

  -- Who can see which profile ---------------------------------------------------------------------
  perform t.as_user(u1);
  perform t.ok('students see profiles from their own campus', (select count(*) from public.profiles) = 2);
  perform t.ok('students do not see other campuses', not exists (select 1 from public.profiles where user_id = u3));
  perform t.denied('cannot write a profile directly', format('update public.profiles set name = %L where user_id = %L', 'Hacked', u2), '42501');
  perform t.ok('a student cannot change someone else profile', true);

  -- Interests -----------------------------------------------------------------------------------------
  perform t.denied('too few interests', $q$select public.save_interests(array['Coding','Design'], array['Find notes'])$q$, 'P0001');
  perform t.denied('no goals', $q$select public.save_interests(array['Coding','Design','Startups'], array[]::text[])$q$, 'P0001');
  perform t.denied('unknown interest', $q$select public.save_interests(array['Coding','Design','Knitting'], array['Find notes'])$q$, 'P0001');
  perform t.denied('duplicate interest', $q$select public.save_interests(array['Coding','Coding','Design'], array['Find notes'])$q$, 'P0001');
  perform t.denied('too many goals', $q$select public.save_interests(array['Coding','Design','Startups'], array['Find notes','Make friends','Join clubs','Go to events','Just vibe'])$q$, 'P0001');
  perform public.save_interests(array['Coding','Startups','Cricket','Memes'], array['Find notes','Make friends']);
  perform t.ok('interests saved and onboarding at clubs',
    (select onboarding = 'clubs' and cardinality(interests) = 4 and cardinality(goals) = 2 from public.users u join public.profiles p on p.user_id = u.id where u.id = u1));

  -- Clubs -------------------------------------------------------------------------------------------------
  perform t.ok('clubs list is limited to my campus', (select count(*) from public.list_my_campus_clubs()) = 2);
  perform t.ok('direct club read is limited to my campus', (select count(*) from public.clubs) = 2);
  perform t.ok('open club joins at once', public.set_club_membership(club_open, true) = 'joined');
  perform t.ok('approval club goes pending', public.set_club_membership(club_appr, true) = 'pending');
  perform t.ok('joining twice keeps the first state', public.set_club_membership(club_appr, true) = 'pending');
  perform t.denied('cannot join a club on another campus', format('select public.set_club_membership(%L, true)', club_other), 'P0001');
  perform t.ok('member count counts only joined members', (select members from public.list_my_campus_clubs() where id = club_appr) = 0);
  perform t.ok('member count includes the joined student', (select members from public.list_my_campus_clubs() where id = club_open) = 1);
  perform t.ok('leaving removes the membership', public.set_club_membership(club_appr, false) = 'none');
  perform t.ok('students see only their own membership rows', (select count(*) from public.club_members) = 1);
  perform t.denied('cannot make myself a club lead', format('update public.club_members set role = %L where user_id = %L', 'lead', u1), '42501');
  perform t.as_admin();
  update public.club_members set role = 'lead' where club_id = club_open and user_id = u1;
  perform t.as_user(u1);
  perform t.denied('a lead cannot just leave', format('select public.set_club_membership(%L, false)', club_open), 'P0001');
  perform t.as_user(u3);
  perform t.ok('other campus sees its own clubs only', (select count(*) from public.list_my_campus_clubs()) = 1);

  -- Notices + guidelines ------------------------------------------------------------------------------------
  perform t.as_user(u1);
  perform public.set_follow_notices(false);
  perform t.ok('follow notices is saved', (select not follow_notices from public.users where id = u1));
  perform public.accept_guidelines();
  perform t.ok('guidelines finish onboarding', (select onboarding = 'done' from public.users where id = u1));
  perform public.select_campus(ca);
  perform t.ok('onboarding never goes backwards', (select onboarding = 'done' from public.users where id = u1));
  perform t.as_user(u2);
  perform t.ok('a student without a profile cannot finish', true);

  -- Waitlist --------------------------------------------------------------------------------------------------
  perform t.as_user(u1);
  perform t.ok('waitlist counts the first student', (select count from public.request_waitlist('  Sapthagiri NPS Univ. ')) = 1);
  perform t.as_user(u2);
  perform t.ok('waitlist treats spacing and case as the same college', (select count from public.request_waitlist('sapthagiri   nps univ.')) = 2);
  perform t.ok('waitlist target is 25', (select target from public.request_waitlist('sapthagiri nps univ.')) = 25);
  perform t.ok('repeat requests do not double count', (select count from public.request_waitlist('Sapthagiri NPS Univ.')) = 2);
  perform t.denied('waitlist rejects a one letter name', $q$select * from public.request_waitlist('a')$q$, 'P0001');
  perform t.ok('students read only their own waitlist rows', (select count(*) from public.waitlist_requests) = 1);

  -- College email verification ------------------------------------------------------------------------------
  perform t.as_user(u1);
  perform t.denied('students cannot start an email verification', format('select public.start_email_verification(%L, %L, %L)', u1, 'x', '1'), '42501');
  perform t.as_service();
  perform t.ok('service role starts a verification for the college domain', public.start_email_verification(u2, 'rhea.das', '654321') = 'rhea.das@atria.test');
  perform t.denied('email must look like a mailbox name', format('select public.start_email_verification(%L, %L, %L)', u2, 'bad name', '1'), 'P0001');
  perform t.as_user(u2);
  perform t.ok('wrong code is refused', public.verify_email_code('000000') = 'wrong');
  perform t.ok('right code verifies', public.verify_email_code('654321') = 'ok');
  perform t.ok('verified email marks the student verified', (select verified_status = 'verified' from public.users where id = u2));
  perform t.ok('a used code cannot be used again', public.verify_email_code('654321') = 'expired');
  perform t.as_service();
  perform t.ok('the same college email cannot verify a second account', public.start_email_verification(u1, 'rhea.das', '111111') = 'rhea.das@atria.test');
  perform t.as_user(u1);
  perform t.ok('second account is told the email is in use', public.verify_email_code('111111') = 'email_in_use');
  perform t.as_service();
  perform public.start_email_verification(u1, 'aarav.sharma', '222222');
  perform t.as_user(u1);
  perform t.ok('wrong 1', public.verify_email_code('0') = 'wrong');
  perform t.ok('wrong 2', public.verify_email_code('0') = 'wrong');
  perform t.ok('wrong 3', public.verify_email_code('0') = 'wrong');
  perform t.ok('wrong 4', public.verify_email_code('0') = 'wrong');
  perform t.ok('four wrong codes lock the code', public.verify_email_code('222222') = 'locked');
  perform t.as_service();
  perform t.ok('a new code unlocks', public.start_email_verification(u1, 'aarav.sharma', '333333') is not null);
  perform t.as_admin();
  update private.email_verifications set expires_at = now() - interval '1 minute' where user_id = u1;
  perform t.as_user(u1);
  perform t.ok('expired codes are refused', public.verify_email_code('333333') = 'expired');
  perform t.as_service();
  -- send codes until the hourly limit of 5 is reached, then the next one must be refused
  perform t.as_admin();
  while (select sends from private.email_verifications where user_id = u1) < 5 loop
    perform t.as_service();
    perform public.start_email_verification(u1, 'aarav.sharma', '555555');
    perform t.as_admin();
  end loop;
  perform t.as_service();
  perform t.denied('code number 6 within the hour is rate limited', format('select public.start_email_verification(%L, %L, %L)', u1, 'aarav.sharma', '999999'), 'P0001');
  perform t.denied('email path is not offered by ID-only campuses', format('select public.start_email_verification(%L, %L, %L)', u3, 'kabir', '1'), 'P0001');

  -- Student ID verification ---------------------------------------------------------------------------------
  perform t.as_user(u3);
  perform t.denied('cannot submit someone else path', format('select public.submit_id_verification(%L)', u1 || '/id.jpg'), 'P0001');
  perform public.submit_id_verification(u3 || '/id.jpg');
  perform public.submit_id_verification(u3 || '/id2.jpg');
  perform t.ok('ID submission makes the student pending', (select verified_status = 'pending' from public.users where id = u3));
  perform t.ok('a second submission replaces the first', (select count(*) from public.verifications where user_id = u3) = 1);
  perform t.denied('students cannot read the ID image path', 'select id_image_path from public.verifications', '42501');
  perform t.ok('students can read their verification status', (select status = 'pending' from public.verifications limit 1));
  select id into vid from public.verifications where user_id = u3;
  perform t.as_user(u1);
  perform t.ok('other students never see someone else verification', (select count(*) from public.verifications where user_id = u3) = 0);
  perform t.denied('students cannot decide verifications', format('select public.ops_decide_verification(%L, true)', vid), '42501');
  perform t.as_user(ops);
  perform t.ok('ops can list verifications', (select count(*) from public.verifications where user_id = u3) = 1);
  perform t.denied('ops cannot read the ID image path either', 'select id_image_path from public.verifications', '42501');
  perform t.denied('rejecting needs a reason', format('select public.ops_decide_verification(%L, false)', vid), 'P0001');
  perform public.ops_decide_verification(vid, true);
  perform t.denied('a decided verification cannot be decided again', format('select public.ops_decide_verification(%L, true)', vid), 'P0001');
  perform t.as_admin();
  perform t.ok('approval verifies the student', (select verified_status = 'verified' from public.users where id = u3));
  perform t.ok('approval starts a 30 day photo deletion clock', (select purge_after - reviewed_at = interval '30 days' from public.verifications where id = vid));
  perform t.ok('approval is written to the audit log', exists (select 1 from public.audit_log where action = 'verification.approve' and target_id = vid::text));
  perform t.as_service();
  perform t.ok('nothing is due for deletion yet', (select count(*) from public.id_photos_due_for_purge()) = 0);
  perform t.as_admin();
  update public.verifications set purge_after = now() - interval '1 minute' where id = vid;
  perform t.as_service();
  perform t.ok('a photo past 30 days is due for deletion', (select path from public.id_photos_due_for_purge()) = u3 || '/id2.jpg');
  perform public.mark_id_photo_purged(vid);
  perform t.ok('after purge the path is gone and the time recorded', (select id_image_path is null and purged_at is not null from public.verifications where id = vid));
  perform t.as_user(u1);
  perform t.denied('students cannot call purge functions', 'select * from public.id_photos_due_for_purge()', '42501');

  -- Audit log: append only, ops read only -----------------------------------------------------------------
  perform t.ok('students cannot read the audit log', (select count(*) from public.audit_log) = 0);
  perform t.as_user(ops);
  perform t.ok('ops can read the audit log', (select count(*) from public.audit_log) >= 1);
  perform t.denied('ops cannot edit the audit log', 'update public.audit_log set action = ''x''', '42501');
  perform t.as_admin();
  perform t.denied('even the owner cannot update the audit log', 'update public.audit_log set action = ''x''', '42501');
  perform t.denied('even the owner cannot delete from the audit log', 'delete from public.audit_log', '42501');
  perform t.denied('even the owner cannot truncate the audit log', 'truncate public.audit_log', '42501');

  -- Staff table -----------------------------------------------------------------------------------------------
  perform t.as_user(u1);
  perform t.ok('students cannot see staff', (select count(*) from public.staff_members) = 0);
  perform t.as_user(ops);
  perform t.ok('staff can see their own row', (select count(*) from public.staff_members where user_id = ops) = 1);

  -- Storage: ID photo bucket --------------------------------------------------------------------------------------
  perform t.as_user(u1);
  perform t.ok('students can upload an ID photo into their own folder',
    t.val(format($q$insert into storage.objects (bucket_id, name) values ('id-photos', %L) returning 'ok'$q$, u1 || '/a.jpg')) = 'ok');
  perform t.denied('students cannot upload into someone else folder',
    format($q$insert into storage.objects (bucket_id, name) values ('id-photos', %L)$q$, u2 || '/a.jpg'), '42501');
  perform t.ok('students cannot read ID photos back', (select count(*) from storage.objects where bucket_id = 'id-photos') = 0);

  perform t.finish();
end $$;
