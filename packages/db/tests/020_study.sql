do $$
declare
  ca uuid := 'b2000000-0000-0000-0000-00000000000a';
  cb uuid := 'b2000000-0000-0000-0000-00000000000b';
  u1 uuid := 'b2000000-0000-0000-0000-000000000001';  -- verified, campus A, CSE 3rd (uploader)
  u2 uuid := 'b2000000-0000-0000-0000-000000000002';  -- verified, campus A, CSE 3rd
  u3 uuid := 'b2000000-0000-0000-0000-000000000003';  -- pending, campus A, CSE 3rd
  u4 uuid := 'b2000000-0000-0000-0000-000000000004';  -- verified, campus B
  u5 uuid := 'b2000000-0000-0000-0000-000000000005';  -- verified, campus A, ECE 1st
  u6 uuid := 'b2000000-0000-0000-0000-000000000006';
  u7 uuid := 'b2000000-0000-0000-0000-000000000007';
  u8 uuid := 'b2000000-0000-0000-0000-000000000008';
  s1 uuid := 'b2000000-0000-0000-0001-000000000001';
  s2 uuid := 'b2000000-0000-0000-0001-000000000002';
  sb uuid := 'b2000000-0000-0000-0001-0000000000bb';
  tt uuid := 'b2000000-0000-0000-0002-000000000001';
  f1 uuid; f2 uuid; f3 uuid; n1 uuid; n2 uuid; dl uuid; r jsonb; j jsonb; slot text; sem int; u uuid;
  today date := (now() at time zone 'Asia/Kolkata')::date;
  dow int;
begin
  dow := extract(isodow from today)::int - 1;
  sem := 6 - case when extract(month from today) >= 7 then 1 else 0 end;
  insert into public.campuses (id, slug, short, name, city, verify_method, status, wave) values
    (ca, 'b2-study-a', 'B2A', 'B2 Study A', 'Bengaluru', 'id', 'live', 2), (cb, 'b2-study-b', 'B2B', 'B2 Study B', 'Bengaluru', 'id', 'live', 2);
  foreach u in array array[u1, u2, u3, u4, u5, u6, u7, u8] loop
    insert into auth.users (id, aud, role, email) values (u, 'authenticated', 'authenticated', u::text || '@b2.test');
    update public.users set campus_id = case when u = u4 then cb else ca end, verified_status = case when u = u3 then 'pending' else 'verified' end where id = u;
    insert into public.profiles (user_id, campus_id, name, username, degree, dept, year)
    values (u, case when u = u4 then cb else ca end, case u when u1 then 'Vikram Patil' else 'Student Number' end,
      'b2s' || right(u::text, 2), 'B.Tech', case when u = u5 then 'ECE' else 'CSE' end, case when u = u5 then '1st' else '3rd' end);
  end loop;
  insert into public.subjects (id, campus_id, code, name, short, sem, branch, tint) values
    (s1, ca, 'B2501', 'Database Management Systems', 'DBMS', sem, 'CSE', 'lime'),
    (s2, ca, 'B2502', 'Operating Systems', 'OS', 2, 'CSE', 'violet'),
    (sb, cb, 'B2501', 'Other Campus Subject', 'OCS', sem, 'CSE', 'plain');
  insert into public.timetables (id, campus_id, branch, name, made_by, made_by_label) values (tt, ca, 'CSE', 'B2 CSE 5A', u1, 'Vikram P.');
  insert into public.timetable_classes (timetable_id, day, position, starts, ends, subject, subject_id, room, is_lab)
  select tt, d, 0, '9:00', '9:55', 'DBMS', s1, 'Room 304', false from generate_series(0, 5) d;
  insert into public.timetable_classes (timetable_id, day, position, starts, ends, subject, subject_id, room, is_lab)
  select tt, d, 1, '11:15', '1:00', 'OS Lab', s2, 'Lab 2', true from generate_series(0, 5) d;

  perform t.ok('every public table has row level security', (select count(*) from pg_tables where schemaname = 'public' and not rowsecurity) = 0);
  perform t.ok('notes bucket is private with a 20 MB limit', (select not public and file_size_limit = 20971520 from storage.buckets where id = 'notes'));

  -- Anonymous visitors
  perform t.as_anon();
  perform t.denied('anon cannot read subjects', 'select * from public.subjects', '42501');
  perform t.denied('anon cannot read notes', 'select id from public.notes', '42501');
  perform t.denied('anon cannot read note files', 'select * from public.note_files', '42501');
  perform t.denied('anon cannot read upvotes', 'select * from public.note_upvotes', '42501');
  perform t.denied('anon cannot read saves', 'select * from public.note_saves', '42501');
  perform t.denied('anon cannot read views', 'select * from public.note_views', '42501');
  perform t.denied('anon cannot read user subjects', 'select * from public.user_subjects', '42501');
  perform t.denied('anon cannot read timetables', 'select id from public.timetables', '42501');
  perform t.denied('anon cannot read timetable classes', 'select * from public.timetable_classes', '42501');
  perform t.denied('anon cannot read adoptions', 'select * from public.timetable_adoptions', '42501');
  perform t.denied('anon cannot read attendance', 'select * from public.attendance_marks', '42501');
  perform t.denied('anon cannot read deadlines', 'select id from public.deadlines', '42501');
  perform t.denied('anon cannot read confirmations', 'select * from public.deadline_confirmations', '42501');
  perform t.denied('anon cannot call study_home', 'select public.study_home()', '42501');
  perform t.denied('anon cannot begin an upload', $q$select public.study_upload_begin('{}')$q$, '42501');

  -- Subjects
  perform t.as_user(u1);
  perform t.ok('students read only their campus subjects', (select count(*) from public.subjects where id in (s1, s2, sb)) = 2);
  perform t.ok('subjects of my branch and semester are mine by default',
    (select (x ->> 'isMine')::boolean from jsonb_array_elements(public.study_subjects()) x where x ->> 'id' = s1::text)
    and not (select (x ->> 'isMine')::boolean from jsonb_array_elements(public.study_subjects()) x where x ->> 'id' = s2::text));
  perform public.study_set_my_subject(s2, true);
  perform public.study_set_my_subject(s1, false);
  perform t.ok('my subjects can be edited', (public.study_subject(s2) ->> 'isMine')::boolean and not (public.study_subject(s1) ->> 'isMine')::boolean);
  perform public.study_set_my_subject(s1, true);
  perform t.ok('home shows semester and branch', public.study_home() ->> 'semLabel' = 'Sem ' || sem || ' CSE');
  perform t.ok('home lists my subjects', jsonb_array_length(public.study_home() -> 'mySubjects') = 2);
  perform t.ok('no confirmed exam means no countdown', public.study_home() -> 'examInDays' = 'null'::jsonb);
  perform t.ok('another campus subject is not returned', public.study_subject(sb) is null);
  perform t.denied('cannot pick another campus subject', format('select public.study_set_my_subject(%L, true)', sb), 'P0001');
  perform t.denied('cannot insert subjects', format('insert into public.subjects (campus_id, code, name, short, sem, branch) values (%L, ''X'', ''XX'', ''X'', 1, ''CSE'')', ca), '42501');
  perform t.denied('cannot write user_subjects directly', format('insert into public.user_subjects values (%L, %L, true)', u2, s1), '42501');
  perform t.as_user(u2);
  perform t.ok('my subject choices are private', (select count(*) from public.user_subjects) = 0);

  -- Upload validation (same reasons as core validateUpload)
  perform t.as_user(u3);
  perform t.denied('pending students cannot upload', $q$select public.study_upload_begin('{"title":"x","rightsConfirmed":true}')$q$, 'P0001');
  perform t.as_user(u1);
  r := jsonb_build_object('title', 'End-sem 2023', 'kind', 'pyq', 'subjectId', s1, 'sem', sem, 'examYear', 2023, 'examLabel', 'End-sem', 'anon', false,
    'rightsConfirmed', true, 'files', '[{"name":"a.pdf","sizeBytes":100,"mime":"application/pdf"}]'::jsonb);
  perform t.ok('rights box is required', public.study_upload_begin(r || '{"rightsConfirmed": false}') ->> 'reason' = 'rights');
  perform t.ok('missing rights box is refused', public.study_upload_begin(r - 'rightsConfirmed') ->> 'reason' = 'rights');
  perform t.ok('title is required', public.study_upload_begin(r || '{"title": "  "}') ->> 'reason' = 'title');
  perform t.ok('long title is refused', public.study_upload_begin(r || jsonb_build_object('title', repeat('a', 81))) ->> 'reason' = 'title');
  perform t.ok('a file is required', public.study_upload_begin(r || '{"files": []}') ->> 'reason' = 'no_file');
  perform t.ok('pdf and photos cannot be mixed', public.study_upload_begin(r || '{"files":[{"mime":"application/pdf","sizeBytes":1},{"mime":"image/png","sizeBytes":1}]}') ->> 'reason' = 'mixed');
  perform t.ok('two pdfs are refused', public.study_upload_begin(r || '{"files":[{"mime":"application/pdf","sizeBytes":1},{"mime":"application/pdf","sizeBytes":1}]}') ->> 'reason' = 'type');
  perform t.ok('other file types are refused', public.study_upload_begin(r || '{"files":[{"mime":"application/zip","sizeBytes":1}]}') ->> 'reason' = 'type');
  perform t.ok('11 photos are refused', public.study_upload_begin(r || jsonb_build_object('files', (select jsonb_agg(jsonb_build_object('mime', 'image/jpeg', 'sizeBytes', 1)) from generate_series(1, 11)))) ->> 'reason' = 'too_many_photos');
  perform t.ok('over 20 MB is refused with the size', public.study_upload_begin(r || '{"files":[{"mime":"application/pdf","sizeBytes":20971521}]}') = '{"ok":false,"reason":"too_large","sizeBytes":20971521}'::jsonb);
  perform t.denied('cannot upload to another campus subject', format('select public.study_upload_begin(%L)', r || jsonb_build_object('subjectId', sb)), 'P0001');

  -- Storage: upload folder, then publish
  perform t.denied('cannot upload without a folder from the database', format($q$insert into storage.objects (bucket_id, name) values ('notes', %L)$q$, u1 || '/a.pdf'), '42501');
  f1 := (public.study_upload_begin(r) ->> 'folder')::uuid;
  perform t.ok('the folder is not the user id', f1 is not null and f1 <> u1);
  perform t.ok('publishing an empty folder says no_file', public.study_upload_finish(f1, r) ->> 'reason' = 'no_file');
  perform t.as_user(u2);
  perform t.denied('cannot upload into someone else folder', format($q$insert into storage.objects (bucket_id, name) values ('notes', %L)$q$, f1 || '/x.pdf'), '42501');
  perform t.denied('cannot publish someone else folder', format('select public.study_upload_finish(%L, %L)', f1, r), 'P0001');
  perform t.as_user(u1);
  insert into storage.objects (bucket_id, name, owner, owner_id, metadata) values ('notes', f1 || '/0.pdf', u1, u1::text, '{"size": 30000000, "mimetype": "application/pdf"}');
  perform t.ok('the real stored size is checked, not the claimed one', public.study_upload_finish(f1, r) ->> 'reason' = 'too_large');
  f1 := (public.study_upload_begin(r) ->> 'folder')::uuid;
  insert into storage.objects (bucket_id, name, owner, owner_id, metadata) values ('notes', f1 || '/0.pdf', u1, u1::text, '{"size": 4000, "mimetype": "application/pdf"}');
  perform t.denied('finish re-checks the rights box and bad kinds', format('select public.study_upload_finish(%L, %L)', f1, r || '{"kind":"textbook"}'), 'P0001');
  perform t.ok('finish refuses without rights', public.study_upload_finish(f1, r || '{"rightsConfirmed": false}') ->> 'reason' = 'rights');
  j := public.study_upload_finish(f1, r);
  n1 := (j ->> 'id')::uuid;
  perform t.ok('named upload published', (j ->> 'ok')::boolean and n1 is not null);
  perform t.denied('a folder publishes only once', format('select public.study_upload_finish(%L, %L)', f1, r), 'P0001');
  perform t.denied('no more files after publishing', format($q$insert into storage.objects (bucket_id, name) values ('notes', %L)$q$, f1 || '/1.pdf'), '42501');

  -- anonymous photo upload
  r := r || jsonb_build_object('kind', 'note', 'anon', true, 'title', 'SQL joins', 'unit', 2, 'files', '[{"mime":"image/jpeg","sizeBytes":10},{"mime":"image/jpeg","sizeBytes":10}]'::jsonb);
  f2 := (public.study_upload_begin(r) ->> 'folder')::uuid;
  insert into storage.objects (bucket_id, name, owner, owner_id, metadata) values
    ('notes', f2 || '/0.jpg', u1, u1::text, '{"size": 10, "mimetype": "image/jpeg"}'), ('notes', f2 || '/1.jpg', u1, u1::text, '{"size": 10, "mimetype": "image/jpeg"}');
  n2 := (public.study_upload_finish(f2, r) ->> 'id')::uuid;
  perform t.as_admin();
  perform t.ok('anonymous files keep no uploader on the storage object',
    (select count(*) from storage.objects where bucket_id = 'notes' and name like f2 || '/%' and owner is null and owner_id is null) = 2);
  perform t.ok('the server keeps the author for Bunk3d staff', (select author_id = u1 and rights_confirmed and file_kind = 'Images' and pages = 2 from public.notes where id = n2));

  perform t.as_user(u1);
  perform t.ok('my uploads shows both, mine', jsonb_array_length(public.study_my_uploads()) = 2
    and not exists (select 1 from jsonb_array_elements(public.study_my_uploads()) x where not (x ->> 'mine')::boolean));
  perform t.ok('my anonymous upload still reads Anonymous', exists (select 1 from jsonb_array_elements(public.study_my_uploads()) x where x ->> 'id' = n2::text and x ->> 'authorLabel' = 'Anonymous'));
  perform t.denied('cannot upvote my own note', format('select public.study_toggle_upvote(%L)', n1), 'P0001');

  -- Reading and anonymity, as a classmate
  perform t.as_user(u2);
  perform t.denied('the author column cannot be read', 'select author_id from public.notes', '42501');
  perform t.denied('select * on notes is refused', 'select * from public.notes', '42501');
  perform t.denied('cannot filter notes by author either', format('select id from public.notes where author_id = %L', u1), '42501');
  perform t.denied('upload slots are not readable', 'select * from private.note_upload_slots', '42501');
  perform t.ok('classmate sees both notes', (select count(*) from public.notes where id in (n1, n2)) = 2);
  perform t.ok('anonymous note json holds no trace of the author',
    position(u1::text in public.study_note(n2)::text) = 0 and position('Vikram' in public.study_note(n2)::text) = 0);
  perform t.ok('anonymous note files and storage rows hold no trace of the author',
    not exists (select 1 from public.note_files f where f.note_id = n2 and position(u1::text in f::text) > 0)
    and not exists (select 1 from storage.objects o where o.bucket_id = 'notes' and o.name like f2 || '/%' and position(u1::text in o::text) > 0));
  perform t.ok('named note shows first name and initial', public.study_note(n1) ->> 'authorLabel' = 'Vikram P.');
  perform t.ok('views count each student once', (public.study_note(n1) ->> 'views')::int = 1);
  perform t.ok('a visible note file can be read from storage', (select count(*) from storage.objects where bucket_id = 'notes' and name = f1 || '/0.pdf') = 1);
  perform t.ok('list filters by kind', jsonb_array_length(public.study_list_notes(s1, 'pyq', 'top')) = 1);
  perform t.ok('list filters by unit', jsonb_array_length(public.study_list_notes(s1, 'note', 'new', 2)) = 1 and jsonb_array_length(public.study_list_notes(s1, 'note', 'new', 3)) = 0);
  perform t.ok('list filters by exam year', jsonb_array_length(public.study_list_notes(s1, 'pyq', 'top', null, 2023)) = 1);
  perform t.ok('subject counts come from real notes', (public.study_subject(s1) ->> 'noteCount')::int = 1 and (public.study_subject(s1) ->> 'pyqCount')::int = 1);

  perform t.ok('upvote toggles on', public.study_toggle_upvote(n1) = '{"upvoted":true,"upvotes":1}'::jsonb);
  perform t.ok('upvote toggles off', public.study_toggle_upvote(n1) = '{"upvoted":false,"upvotes":0}'::jsonb);
  perform public.study_toggle_upvote(n1);
  perform t.ok('trending puts the upvoted note first', public.study_home() -> 'trending' -> 0 ->> 'id' = n1::text);
  perform t.ok('save toggles on', public.study_toggle_save(n2) = '{"saved":true,"saves":1}'::jsonb);
  perform t.ok('saved notes lists it', jsonb_array_length(public.study_saved_notes()) = 1);
  perform t.denied('cannot write upvotes directly', format('insert into public.note_upvotes (note_id, user_id) values (%L, %L)', n2, u2), '42501');
  perform t.denied('cannot write saves directly', format('delete from public.note_saves where note_id = %L', n2), '42501');
  perform t.denied('cannot write notes directly', format('update public.notes set upvotes = 99 where id = %L', n1), '42501');
  perform t.denied('cannot write note files directly', format('delete from public.note_files where note_id = %L', n1), '42501');
  perform t.denied('cannot read view rows', 'select * from public.note_views', '42501');
  perform t.as_user(u1);
  perform t.ok('others cannot see who upvoted or saved', (select count(*) from public.note_upvotes) = 0 and (select count(*) from public.note_saves) = 0);

  perform t.as_user(u3);
  perform t.ok('pending students can read and save', jsonb_array_length(public.study_list_notes(s1, 'pyq', 'top')) = 1 and (public.study_toggle_save(n1) ->> 'saved')::boolean);
  perform t.denied('pending students cannot upvote', format('select public.study_toggle_upvote(%L)', n1), 'P0001');

  perform t.as_user(u4);
  perform t.ok('other campus sees no notes', (select count(*) from public.notes where id in (n1, n2)) = 0 and public.study_note(n1) is null and jsonb_array_length(public.study_list_notes(s1, 'pyq', 'top')) = 0);
  perform t.ok('other campus cannot read the files', (select count(*) from public.note_files where note_id in (n1, n2)) = 0
    and (select count(*) from storage.objects where bucket_id = 'notes' and (name like f1 || '/%' or name like f2 || '/%')) = 0);
  perform t.denied('other campus cannot upvote', format('select public.study_toggle_upvote(%L)', n1), 'P0001');
  perform t.denied('other campus cannot save', format('select public.study_toggle_save(%L)', n1), 'P0001');

  -- Blocks hide named notes, but never anonymous ones (that would reveal the author)
  perform t.as_admin();
  insert into public.blocks values (u5, u1);
  perform t.as_user(u5);
  perform t.ok('a blocked pair does not see each other named notes', public.study_note(n1) is null and (select count(*) from public.notes where id = n1) = 0);
  perform t.ok('blocking does not unmask anonymous notes', public.study_note(n2) is not null);

  perform t.as_admin();
  update public.notes set status = 'removed' where id = n2;
  perform t.as_user(u2);
  perform t.ok('removed notes disappear', public.study_note(n2) is null and (select count(*) from public.notes where id = n2) = 0
    and jsonb_array_length(public.study_saved_notes()) = 0 and (select count(*) from storage.objects where bucket_id = 'notes' and name like f2 || '/%') = 0);
  perform t.ok('an old save can still be removed', not (public.study_toggle_save(n2) ->> 'saved')::boolean);

  -- Timetable and attendance
  perform t.ok('timetables of my branch', jsonb_array_length(public.study_timetables()) = 1 and public.study_timetables() -> 0 ->> 'madeBy' = 'Vikram P.');
  perform t.ok('no timetable until adopted', public.study_my_timetable() is null);
  j := public.study_adopt_timetable(tt);
  perform t.ok('adopting counts me', (j ->> 'adopted')::boolean and (j ->> 'adoptedBy')::int = 1 and jsonb_array_length(j -> 'days') = 6);
  perform public.study_set_timetable_reminders(false);
  perform t.ok('reminders are saved', not (public.study_my_timetable() ->> 'remindersOn')::boolean);
  perform t.denied('the maker id is not readable', 'select made_by from public.timetables', '42501');
  perform t.denied('cannot write timetables', format('delete from public.timetables where id = %L', tt), '42501');
  perform t.denied('cannot write classes', format('delete from public.timetable_classes where timetable_id = %L', tt), '42501');
  perform t.denied('cannot write adoptions', format('delete from public.timetable_adoptions where user_id = %L', u2), '42501');
  if dow <= 5 then
    j := public.study_attendance();
    slot := j -> 'today' -> 0 ->> 'slotId';
    perform t.ok('today lists the classes', jsonb_array_length(j -> 'today') = 2 and j -> 'today' -> 0 -> 'mark' = 'null'::jsonb);
    j := public.study_mark_attendance(slot, 'absent');
    j := public.study_mark_attendance(slot, 'present');
    perform t.ok('changing a mark does not double count',
      (select (x ->> 'total')::int = 1 and (x ->> 'attended')::int = 1 from jsonb_array_elements(j -> 'subjects') x where x ->> 'id' = s1::text));
    perform t.denied('only today can be marked', format('select public.study_mark_attendance(%L, ''present'')', (today - 1)::text || ':' || split_part(slot, ':', 2)), 'P0001');
    perform t.denied('mark must be present or absent', format('select public.study_mark_attendance(%L, ''late'')', slot), 'P0001');
    perform t.denied('cannot write attendance directly', 'delete from public.attendance_marks', '42501');
    perform t.ok('I see my marks', (select count(*) from public.attendance_marks) = 1);
    perform t.as_user(u1);
    perform t.ok('attendance is private', (select count(*) from public.attendance_marks) = 0);
    perform t.denied('cannot mark a class without adopting', format('select public.study_mark_attendance(%L, ''present'')', slot), 'P0001');
  end if;
  perform t.as_user(u5);
  perform t.ok('another branch is not offered this timetable', jsonb_array_length(public.study_timetables()) = 0);
  perform t.denied('another branch cannot adopt it', format('select public.study_adopt_timetable(%L)', tt), 'P0001');
  perform t.as_user(u4);
  perform t.ok('other campus cannot read the timetable', (select count(*) from public.timetables where id = tt) = 0 and (select count(*) from public.timetable_classes where timetable_id = tt) = 0);

  -- Deadlines
  perform t.as_user(u3);
  perform t.denied('pending students cannot add deadlines', $q$select public.study_add_deadline('EXAM', 'Viva', '', now() + interval '3 days')$q$, 'P0001');
  perform t.as_user(u1);
  perform t.denied('bad type is refused', $q$select public.study_add_deadline('PARTY', 'Viva', '', now() + interval '3 days')$q$, 'P0001');
  perform t.denied('empty title is refused', $q$select public.study_add_deadline('EXAM', ' ', '', now() + interval '3 days')$q$, 'P0001');
  perform t.denied('past dates are refused', $q$select public.study_add_deadline('EXAM', 'Viva', '', now() - interval '3 days')$q$, 'P0001');
  j := public.study_add_deadline('EXAM', ' End-sem begins ', 'Timetable in Notices', now() + interval '27 days' - interval '1 hour');
  dl := (j ->> 'id')::uuid;
  perform t.ok('the adder is the first vote and it starts unconfirmed', (j ->> 'votes')::int = 1 and not (j ->> 'confirmed')::boolean and (j ->> 'confirmedByMe')::boolean and j ->> 'title' = 'End-sem begins');
  perform t.denied('the adder id is not readable', 'select created_by from public.deadlines', '42501');
  perform t.denied('cannot write deadlines', format('delete from public.deadlines where id = %L', dl), '42501');
  perform t.denied('cannot write confirmations', format('insert into public.deadline_confirmations (deadline_id, user_id) values (%L, %L)', dl, u2), '42501');
  foreach u in array array[u2, u6, u7] loop
    perform t.as_user(u);
    perform public.study_confirm_deadline(dl);
  end loop;
  perform t.ok('four votes are not enough', not (public.study_deadlines() -> 0 ->> 'confirmed')::boolean);
  perform t.ok('I see only my own confirmation', (select count(*) from public.deadline_confirmations) = 1);
  perform t.as_user(u8);
  perform t.ok('the fifth vote confirms', (public.study_confirm_deadline(dl) ->> 'confirmed')::boolean);
  perform t.ok('a confirmed exam drives the countdown', (public.study_home() ->> 'examInDays')::int = 27);
  perform t.ok('a second tap removes my vote', (public.study_confirm_deadline(dl) ->> 'votes')::int = 4);
  perform t.ok('losing the fifth vote removes the countdown', public.study_home() -> 'examInDays' = 'null'::jsonb);
  perform t.as_user(u3);
  perform t.ok('pending students read deadlines', jsonb_array_length(public.study_deadlines()) = 1);
  perform t.denied('pending students cannot confirm', format('select public.study_confirm_deadline(%L)', dl), 'P0001');
  perform t.as_user(u5);
  perform t.ok('another section sees nothing', jsonb_array_length(public.study_deadlines()) = 0 and (select count(*) from public.deadlines where id = dl) = 0);
  perform t.denied('another section cannot confirm', format('select public.study_confirm_deadline(%L)', dl), 'P0001');
  perform t.as_user(u4);
  perform t.ok('another campus sees nothing', jsonb_array_length(public.study_deadlines()) = 0);

  -- Restrictions
  perform t.as_admin();
  insert into public.strikes (user_id, reason) values (u2, 'one'), (u2, 'two');
  perform t.as_user(u2);
  perform t.denied('a muted student cannot upvote', format('select public.study_toggle_upvote(%L)', n1), 'P0001');
  perform t.denied('a muted student cannot upload', $q$select public.study_upload_begin('{}')$q$, 'P0001');

  perform t.finish();
end $$;
