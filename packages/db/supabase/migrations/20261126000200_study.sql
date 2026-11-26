-- Study (HANDOFF section 4): notes and PYQs, timetables, the personal attendance tracker and classmate deadlines.
-- Everything is scoped to the caller's campus. The uploader of a note is never readable by any client: notes.author_id
-- has no column grant, and file paths use a random folder, never the uploader's id.

-- ---------------------------------------------------------------------------
-- Subjects and "My subjects"
-- ---------------------------------------------------------------------------
create table public.subjects (
  id uuid primary key default gen_random_uuid(),
  campus_id uuid not null references public.campuses (id) on delete cascade,
  code text not null check (char_length(code) between 1 and 20),
  name text not null check (char_length(name) between 2 and 120),
  short text not null check (char_length(short) between 1 and 12),
  sem smallint not null check (sem between 1 and 12),
  branch text not null,
  tint text not null default 'plain' check (tint in ('lime', 'violet', 'plain')),
  seed boolean not null default false,
  created_at timestamptz not null default now(),
  unique (campus_id, code)
);
alter table public.subjects enable row level security;
create policy subjects_read_campus on public.subjects for select to authenticated using (campus_id = private.my_campus());
grant select on public.subjects to authenticated;

-- Only explicit choices are stored. With no row, a subject is "mine" when it matches the student's branch and semester.
create table public.user_subjects (
  user_id uuid not null references public.users (id) on delete cascade,
  subject_id uuid not null references public.subjects (id) on delete cascade,
  mine boolean not null,
  primary key (user_id, subject_id)
);
alter table public.user_subjects enable row level security;
create policy user_subjects_read_own on public.user_subjects for select to authenticated using (user_id = (select auth.uid()));
grant select on public.user_subjects to authenticated;

-- ---------------------------------------------------------------------------
-- Notes
-- ---------------------------------------------------------------------------
create table public.notes (
  id uuid primary key default gen_random_uuid(),
  campus_id uuid not null references public.campuses (id) on delete cascade,
  subject_id uuid not null references public.subjects (id) on delete cascade,
  author_id uuid references public.users (id) on delete cascade, -- never granted to clients
  is_anon boolean not null default false,
  kind text not null check (kind in ('note', 'pyq')),
  title text not null check (char_length(title) between 1 and 80),
  file_kind text not null check (file_kind in ('PDF', 'Images')),
  pages smallint not null default 1 check (pages >= 1),
  sem smallint check (sem between 1 and 12),
  exam_year smallint,
  exam_label text check (char_length(exam_label) <= 40),
  unit smallint check (unit between 1 and 20),
  rights_confirmed boolean not null check (rights_confirmed),
  upvotes integer not null default 0,
  saves integer not null default 0,
  views integer not null default 0,
  preview jsonb not null default '[]'::jsonb,
  status text not null default 'live' check (status in ('live', 'hidden', 'removed')),
  seed boolean not null default false,
  created_at timestamptz not null default now()
);
create index notes_subject_idx on public.notes (subject_id, kind, status);
create index notes_campus_idx on public.notes (campus_id, status, upvotes desc);
create index notes_author_idx on public.notes (author_id);

create table public.note_files (
  note_id uuid not null references public.notes (id) on delete cascade,
  position smallint not null,
  path text not null unique,
  size_bytes bigint not null check (size_bytes between 0 and 20971520),
  mime text not null,
  primary key (note_id, position)
);

create table public.note_upvotes (
  note_id uuid not null references public.notes (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (note_id, user_id)
);
create table public.note_saves (
  note_id uuid not null references public.notes (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (note_id, user_id)
);
create index note_saves_user_idx on public.note_saves (user_id, created_at desc);
create table public.note_views (
  note_id uuid not null references public.notes (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  primary key (note_id, user_id)
);

-- One random upload folder per upload. It is how a student may write to storage without their id appearing in the path.
create table private.note_upload_slots (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  note_id uuid references public.notes (id) on delete set null,
  created_at timestamptz not null default now()
);

create function private.study_note_visible(p_note uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.notes n
    where n.id = p_note and n.campus_id = private.my_campus()
      and (n.author_id = (select auth.uid())
        or (n.status = 'live'
          -- Anonymous notes are NOT hidden by blocks: if they vanished when you blocked someone, blocking would unmask them.
          and (n.is_anon or n.author_id is null or not private.blocked_between((select auth.uid()), n.author_id))))
  )
$$;

alter table public.notes enable row level security;
create policy notes_read_campus on public.notes for select to authenticated using (private.study_note_visible(id));
grant select (id, campus_id, subject_id, is_anon, kind, title, file_kind, pages, sem, exam_year, exam_label, unit,
  upvotes, saves, views, status, seed, created_at) on public.notes to authenticated;

alter table public.note_files enable row level security;
create policy note_files_read on public.note_files for select to authenticated using (private.study_note_visible(note_id));
grant select on public.note_files to authenticated;

alter table public.note_upvotes enable row level security;
create policy note_upvotes_read_own on public.note_upvotes for select to authenticated using (user_id = (select auth.uid()));
grant select on public.note_upvotes to authenticated;
alter table public.note_saves enable row level security;
create policy note_saves_read_own on public.note_saves for select to authenticated using (user_id = (select auth.uid()));
grant select on public.note_saves to authenticated;
alter table public.note_views enable row level security; -- no policies, no grants: counted by functions only

create function private.study_note_counters() returns trigger
language plpgsql security definer set search_path = '' as $$
declare d integer := case when tg_op = 'INSERT' then 1 else -1 end; nid uuid;
begin
  if tg_op = 'INSERT' then nid := new.note_id; else nid := old.note_id; end if;
  if tg_table_name = 'note_upvotes' then update public.notes set upvotes = greatest(0, upvotes + d) where id = nid;
  elsif tg_table_name = 'note_saves' then update public.notes set saves = greatest(0, saves + d) where id = nid;
  elsif tg_op = 'INSERT' then update public.notes set views = views + 1 where id = nid;
  end if;
  return null;
end $$;
create trigger note_upvotes_count after insert or delete on public.note_upvotes for each row execute function private.study_note_counters();
create trigger note_saves_count after insert or delete on public.note_saves for each row execute function private.study_note_counters();
create trigger note_views_count after insert on public.note_views for each row execute function private.study_note_counters();

-- ---------------------------------------------------------------------------
-- Storage: private bucket. Write only into an upload folder the database gave you; read what you may see.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('notes', 'notes', false, 20971520, array['application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif'])
on conflict (id) do nothing;

create function private.study_owns_open_slot(p_folder text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.note_upload_slots s
    where s.id::text = p_folder and s.user_id = (select auth.uid()) and s.note_id is null and s.created_at > now() - interval '1 day')
$$;

create function private.study_can_read_file(p_path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.note_files f where f.path = p_path and private.study_note_visible(f.note_id))
$$;

create policy notes_files_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'notes' and private.study_owns_open_slot((storage.foldername(name))[1]));
create policy notes_files_read on storage.objects for select to authenticated
  using (bucket_id = 'notes' and (private.study_can_read_file(name) or private.study_owns_open_slot((storage.foldername(name))[1])));
-- Only to clean up an upload that never became a note.
create policy notes_files_delete_unpublished on storage.objects for delete to authenticated
  using (bucket_id = 'notes' and private.study_owns_open_slot((storage.foldername(name))[1]));

-- ---------------------------------------------------------------------------
-- Timetables, attendance, deadlines (wave 2)
-- ---------------------------------------------------------------------------
create table public.timetables (
  id uuid primary key default gen_random_uuid(),
  campus_id uuid not null references public.campuses (id) on delete cascade,
  branch text not null,
  name text not null,
  made_by uuid references public.users (id) on delete set null, -- not granted to clients
  made_by_label text not null,
  seed boolean not null default false,
  created_at timestamptz not null default now(),
  unique (campus_id, name)
);
create table public.timetable_classes (
  id uuid primary key default gen_random_uuid(),
  timetable_id uuid not null references public.timetables (id) on delete cascade,
  day smallint not null check (day between 0 and 5), -- 0 = Monday
  position smallint not null,
  starts text not null,
  ends text not null,
  subject text not null,
  subject_id uuid references public.subjects (id) on delete set null,
  room text not null default '',
  is_lab boolean not null default false,
  unique (timetable_id, day, position)
);
create table public.timetable_adoptions (
  user_id uuid primary key references public.users (id) on delete cascade,
  timetable_id uuid not null references public.timetables (id) on delete cascade,
  reminders_on boolean not null default true
);
create index timetable_adoptions_tt_idx on public.timetable_adoptions (timetable_id);

alter table public.timetables enable row level security;
create policy timetables_read_campus on public.timetables for select to authenticated using (campus_id = private.my_campus());
grant select (id, campus_id, branch, name, made_by_label, seed, created_at) on public.timetables to authenticated;
alter table public.timetable_classes enable row level security;
create policy timetable_classes_read on public.timetable_classes for select to authenticated
  using (exists (select 1 from public.timetables t where t.id = timetable_id and t.campus_id = private.my_campus()));
grant select on public.timetable_classes to authenticated;
alter table public.timetable_adoptions enable row level security;
create policy timetable_adoptions_read_own on public.timetable_adoptions for select to authenticated using (user_id = (select auth.uid()));
grant select on public.timetable_adoptions to authenticated;

create table public.attendance_marks (
  user_id uuid not null references public.users (id) on delete cascade,
  class_id uuid not null, -- no foreign key: history stays if a timetable is edited
  on_date date not null,
  subject_id uuid not null references public.subjects (id) on delete cascade,
  mark text not null check (mark in ('present', 'absent')),
  primary key (user_id, class_id, on_date)
);
alter table public.attendance_marks enable row level security;
create policy attendance_read_own on public.attendance_marks for select to authenticated using (user_id = (select auth.uid()));
grant select on public.attendance_marks to authenticated;

create table public.deadlines (
  id uuid primary key default gen_random_uuid(),
  campus_id uuid not null references public.campuses (id) on delete cascade,
  branch text not null,
  study_year smallint not null,
  type text not null check (type in ('ASSIGNMENT', 'INTERNAL', 'EXAM', 'FEES')),
  title text not null check (char_length(title) between 1 and 120),
  meta text not null default '' check (char_length(meta) <= 200),
  due_at timestamptz not null,
  created_by uuid references public.users (id) on delete set null, -- not granted to clients
  seed boolean not null default false,
  created_at timestamptz not null default now()
);
create index deadlines_section_idx on public.deadlines (campus_id, branch, study_year, due_at);
create table public.deadline_confirmations (
  deadline_id uuid not null references public.deadlines (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (deadline_id, user_id)
);

-- The student's section: branch and year of study from their profile.
create function private.study_my_branch() returns text
language sql stable security definer set search_path = '' as $$
  select dept from public.profiles where user_id = (select auth.uid())
$$;
create function private.study_my_year() returns integer
language sql stable security definer set search_path = '' as $$
  select substring(year from '[1-6]')::integer from public.profiles where user_id = (select auth.uid())
$$;
-- Odd semester July to December, even semester January to June (India time).
create function private.study_my_sem() returns integer
language sql stable security definer set search_path = '' as $$
  select private.study_my_year() * 2 - case when extract(month from now() at time zone 'Asia/Kolkata') >= 7 then 1 else 0 end
$$;
-- PLACEHOLDER (core DEADLINE_CONFIRM_VOTES): the owner has not fixed this number.
create function private.study_confirm_votes() returns integer
language sql immutable set search_path = '' as $$ select 5 $$;

create function private.study_deadline_visible(p_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.deadlines d where d.id = p_id
    and d.campus_id = private.my_campus() and d.branch = private.study_my_branch() and d.study_year = private.study_my_year()
    and (d.created_by is null or not private.blocked_between((select auth.uid()), d.created_by)))
$$;

alter table public.deadlines enable row level security;
create policy deadlines_read_section on public.deadlines for select to authenticated using (private.study_deadline_visible(id));
grant select (id, campus_id, branch, study_year, type, title, meta, due_at, seed, created_at) on public.deadlines to authenticated;
alter table public.deadline_confirmations enable row level security;
create policy deadline_confirmations_read_own on public.deadline_confirmations for select to authenticated using (user_id = (select auth.uid()));
grant select on public.deadline_confirmations to authenticated;

-- ---------------------------------------------------------------------------
-- Shapes returned to the app (contract field names)
-- ---------------------------------------------------------------------------
create function private.study_ms(t timestamptz) returns bigint
language sql immutable set search_path = '' as $$ select floor(extract(epoch from t) * 1000)::bigint $$;

create function private.study_subject_json(s public.subjects) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', s.id, 'code', s.code, 'name', s.name, 'short', s.short, 'sem', s.sem, 'branch', s.branch, 'tint', s.tint,
    'noteCount', (select count(*) from public.notes n where n.subject_id = s.id and n.kind = 'note' and n.status = 'live' and private.study_note_visible(n.id)),
    'pyqCount', (select count(*) from public.notes n where n.subject_id = s.id and n.kind = 'pyq' and n.status = 'live' and private.study_note_visible(n.id)),
    'isMine', coalesce(
      (select u.mine from public.user_subjects u where u.user_id = (select auth.uid()) and u.subject_id = s.id),
      s.branch = private.study_my_branch() and s.sem = private.study_my_sem(), false))
    || case when s.seed then '{"seed": true}'::jsonb else '{}'::jsonb end
$$;

create function private.study_note_json(n public.notes) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', n.id, 'subjectId', n.subject_id,
    'subjectShort', (select short from public.subjects where id = n.subject_id),
    'kind', n.kind, 'title', n.title, 'fileKind', n.file_kind, 'pages', n.pages,
    'authorLabel', case
      when n.is_anon then 'Anonymous'
      when n.author_id = (select auth.uid()) then coalesce((select name from public.profiles where user_id = n.author_id), 'You')
      else coalesce((select split_part(name, ' ', 1) || case when split_part(name, ' ', 2) <> '' then ' ' || left(split_part(name, ' ', 2), 1) || '.' else '' end
                     from public.profiles where user_id = n.author_id), 'Anonymous') end,
    'isAnon', n.is_anon, 'examYear', n.exam_year, 'examLabel', n.exam_label, 'unit', n.unit,
    'upvotes', n.upvotes, 'saves', n.saves, 'views', n.views, 'createdAt', private.study_ms(n.created_at),
    'upvoted', exists (select 1 from public.note_upvotes v where v.note_id = n.id and v.user_id = (select auth.uid())),
    'saved', exists (select 1 from public.note_saves v where v.note_id = n.id and v.user_id = (select auth.uid())),
    'mine', coalesce(n.author_id = (select auth.uid()), false),
    'seed', case when n.seed then true end))
$$;

create function private.study_deadline_json(d public.deadlines) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', d.id, 'type', d.type, 'title', d.title, 'meta', d.meta, 'dueAt', private.study_ms(d.due_at),
    'votes', v.n, 'confirmed', v.n >= private.study_confirm_votes(),
    'confirmedByMe', exists (select 1 from public.deadline_confirmations c where c.deadline_id = d.id and c.user_id = (select auth.uid())))
    || case when d.seed then '{"seed": true}'::jsonb else '{}'::jsonb end
  from (select count(*)::integer as n from public.deadline_confirmations c where c.deadline_id = d.id) v
$$;

create function private.study_timetable_json(t public.timetables) returns jsonb
language sql stable security definer set search_path = '' as $$
  with wk as (select date_trunc('week', now() at time zone 'Asia/Kolkata')::date as monday),
  me as (select timetable_id, reminders_on from public.timetable_adoptions where user_id = (select auth.uid()))
  select jsonb_build_object(
    'id', t.id, 'name', t.name, 'madeBy', t.made_by_label,
    'adoptedBy', (select count(*) from public.timetable_adoptions a where a.timetable_id = t.id),
    'adopted', coalesce((select timetable_id = t.id from me), false),
    'remindersOn', coalesce((select reminders_on from me), true),
    'days', (select jsonb_agg(jsonb_build_object(
        'label', (array['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'])[d + 1],
        'date', to_char(wk.monday + d, 'DD'),
        'classes', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', c.id, 'start', c.starts, 'end', c.ends, 'subject', c.subject, 'room', c.room,
                       'tag', case when c.is_lab then 'Lab' end)) order by c.position)
                     from public.timetable_classes c where c.timetable_id = t.id and c.day = d), '[]'::jsonb)) order by d)
      from generate_series(0, 5) d, wk))
    || case when t.seed then '{"seed": true}'::jsonb else '{}'::jsonb end
$$;

-- ---------------------------------------------------------------------------
-- Subjects and notes
-- ---------------------------------------------------------------------------
create function public.study_subjects() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user();
  return coalesce((select jsonb_agg(private.study_subject_json(s) order by s.sem, s.code) from public.subjects s where s.campus_id = private.my_campus()), '[]'::jsonb);
end $$;

create function public.study_subject(p_subject uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user();
  return (select private.study_subject_json(s) from public.subjects s where s.id = p_subject and s.campus_id = private.my_campus());
end $$;

create function public.study_set_my_subject(p_subject uuid, p_mine boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  if not exists (select 1 from public.subjects where id = p_subject and campus_id = private.my_campus()) then
    raise exception 'not_found' using errcode = 'P0001';
  end if;
  insert into public.user_subjects (user_id, subject_id, mine) values (uid, p_subject, coalesce(p_mine, false))
  on conflict (user_id, subject_id) do update set mine = excluded.mine;
end $$;

create function public.study_home() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare mine jsonb; sem integer; due timestamptz;
begin
  perform private.require_user();
  select coalesce(jsonb_agg(j order by j ->> 'code'), '[]'::jsonb) into mine
  from (select private.study_subject_json(s) as j from public.subjects s where s.campus_id = private.my_campus()) x
  where (j ->> 'isMine')::boolean;
  sem := coalesce(private.study_my_sem(), (select max((m ->> 'sem')::integer) from jsonb_array_elements(mine) m));
  select min(d.due_at) into due from public.deadlines d
  where d.type = 'EXAM' and d.due_at >= now() and private.study_deadline_visible(d.id)
    and (select count(*) from public.deadline_confirmations c where c.deadline_id = d.id) >= private.study_confirm_votes();
  return jsonb_build_object(
    'semLabel', btrim(coalesce('Sem ' || sem || ' ', '') || coalesce(private.study_my_branch(), '')),
    'mySubjects', mine,
    'trending', coalesce((select jsonb_agg(private.study_note_json(t) order by t.upvotes desc, t.created_at desc) from (
        select n.* from public.notes n where n.campus_id = private.my_campus() and n.status = 'live' and private.study_note_visible(n.id)
        order by n.upvotes desc, n.created_at desc limit 2) t), '[]'::jsonb),
    'examInDays', case when due is null then null else ceil(extract(epoch from due - now()) / 86400)::integer end);
end $$;

create function public.study_list_notes(p_subject uuid, p_kind text, p_sort text, p_unit integer default null, p_exam_year integer default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user();
  return coalesce((select jsonb_agg(private.study_note_json(n)
      order by case when p_sort = 'new' then 0 else n.upvotes end desc, n.created_at desc)
    from public.notes n
    where n.subject_id = p_subject and n.kind = p_kind and n.campus_id = private.my_campus() and n.status = 'live'
      and (p_unit is null or n.unit = p_unit) and (p_exam_year is null or n.exam_year = p_exam_year)
      and private.study_note_visible(n.id)), '[]'::jsonb);
end $$;

-- Note plus the storage paths of its files (the adapter turns them into signed URLs). Counts one view per student.
create function public.study_note(p_note uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); n public.notes;
begin
  select * into n from public.notes where id = p_note and status = 'live';
  if not found or not private.study_note_visible(p_note) then return null; end if;
  if n.author_id is distinct from uid then
    insert into public.note_views (note_id, user_id) values (p_note, uid) on conflict do nothing;
    select * into n from public.notes where id = p_note;
  end if;
  return private.study_note_json(n) || jsonb_build_object(
    'subjectName', (select name from public.subjects where id = n.subject_id),
    'uploadedLabel', to_char(n.created_at at time zone 'Asia/Kolkata', 'FMDD Mon'),
    'previewPages', n.preview,
    'files', coalesce((select jsonb_agg(jsonb_build_object('path', f.path, 'mime', f.mime) order by f.position) from public.note_files f where f.note_id = n.id), '[]'::jsonb));
end $$;

create function public.study_toggle_upvote(p_note uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_poster(); n public.notes; up boolean;
begin
  select * into n from public.notes where id = p_note and status = 'live' for update;
  if not found or not private.study_note_visible(p_note) then raise exception 'not_found' using errcode = 'P0001'; end if;
  if n.author_id = uid then raise exception 'own_note' using errcode = 'P0001'; end if;
  delete from public.note_upvotes where note_id = p_note and user_id = uid;
  up := not found;
  if up then insert into public.note_upvotes (note_id, user_id) values (p_note, uid); end if;
  return jsonb_build_object('upvoted', up, 'upvotes', (select upvotes from public.notes where id = p_note));
end $$;

create function public.study_toggle_save(p_note uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); sv boolean;
begin
  perform 1 from public.notes where id = p_note for update;
  delete from public.note_saves where note_id = p_note and user_id = uid;
  sv := not found;
  if sv then
    -- Saving needs the note to be visible now; removing an old save always works.
    if not private.study_note_visible(p_note) or not exists (select 1 from public.notes where id = p_note and status = 'live') then
      raise exception 'not_found' using errcode = 'P0001';
    end if;
    insert into public.note_saves (note_id, user_id) values (p_note, uid);
  end if;
  return jsonb_build_object('saved', sv, 'saves', (select saves from public.notes where id = p_note));
end $$;

create function public.study_saved_notes() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return coalesce((select jsonb_agg(private.study_note_json(n) order by s.created_at desc)
    from public.note_saves s join public.notes n on n.id = s.note_id
    where s.user_id = uid and n.status = 'live' and private.study_note_visible(n.id)), '[]'::jsonb);
end $$;

create function public.study_my_uploads() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return coalesce((select jsonb_agg(private.study_note_json(n) order by n.created_at desc)
    from public.notes n where n.author_id = uid and n.status <> 'removed'), '[]'::jsonb);
end $$;

-- Same checks, same order and same reasons as core validateUpload. p_files: [{ "sizeBytes": n, "mime": "..." }].
create function private.study_check_upload(p_title text, p_rights boolean, p_files jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare total integer; images integer; big bigint; t text := btrim(coalesce(p_title, ''));
begin
  if p_rights is not true then return jsonb_build_object('ok', false, 'reason', 'rights'); end if;
  if char_length(t) = 0 or char_length(t) > 80 then return jsonb_build_object('ok', false, 'reason', 'title'); end if;
  if p_files is null or jsonb_typeof(p_files) <> 'array' or jsonb_array_length(p_files) = 0 then
    return jsonb_build_object('ok', false, 'reason', 'no_file');
  end if;
  total := jsonb_array_length(p_files);
  select count(*) into images from jsonb_array_elements(p_files) f where f ->> 'mime' like 'image/%';
  if images > 0 and images <> total then return jsonb_build_object('ok', false, 'reason', 'mixed'); end if;
  if images = 0 and (total > 1 or (p_files -> 0 ->> 'mime') is distinct from 'application/pdf') then
    return jsonb_build_object('ok', false, 'reason', 'type');
  end if;
  if images > 10 then return jsonb_build_object('ok', false, 'reason', 'too_many_photos'); end if;
  if images > 0 and exists (select 1 from jsonb_array_elements(p_files) f
      where f ->> 'mime' not in ('image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif')) then
    return jsonb_build_object('ok', false, 'reason', 'type');
  end if;
  select (f ->> 'sizeBytes')::bigint into big from jsonb_array_elements(p_files) with ordinality as x(f, i)
  where coalesce((f ->> 'sizeBytes')::bigint, 0) > 20971520 order by i limit 1;
  if big is not null then return jsonb_build_object('ok', false, 'reason', 'too_large', 'sizeBytes', big); end if;
  return jsonb_build_object('ok', true);
end $$;

-- Step 1: check the form and hand out an upload folder.
create function public.study_upload_begin(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_poster(); chk jsonb; slot uuid;
begin
  chk := private.study_check_upload(p_input ->> 'title', (p_input ->> 'rightsConfirmed')::boolean, p_input -> 'files');
  if not (chk ->> 'ok')::boolean then return chk; end if;
  if not exists (select 1 from public.subjects where id = (p_input ->> 'subjectId')::uuid and campus_id = private.my_campus()) then
    raise exception 'not_found' using errcode = 'P0001';
  end if;
  insert into private.note_upload_slots (user_id) values (uid) returning id into slot;
  return jsonb_build_object('ok', true, 'folder', slot);
end $$;

-- Step 2: publish what is really in the folder. Sizes and types come from storage, never from the client.
create function public.study_upload_finish(p_folder uuid, p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := private.require_poster(); slot private.note_upload_slots; files jsonb; chk jsonb; nid uuid; images boolean;
  v_kind text := p_input ->> 'kind'; v_anon boolean := coalesce((p_input ->> 'anon')::boolean, false);
  v_year integer := (p_input ->> 'examYear')::integer;
begin
  select * into slot from private.note_upload_slots where id = p_folder and user_id = uid for update;
  if not found or slot.note_id is not null then raise exception 'not_found' using errcode = 'P0001'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('path', o.name, 'sizeBytes', coalesce((o.metadata ->> 'size')::bigint, 0), 'mime', coalesce(o.metadata ->> 'mimetype', '')) order by o.name), '[]'::jsonb)
    into files from storage.objects o where o.bucket_id = 'notes' and o.name like p_folder::text || '/%';
  chk := private.study_check_upload(p_input ->> 'title', (p_input ->> 'rightsConfirmed')::boolean, files);
  if not (chk ->> 'ok')::boolean then return chk; end if;
  if not exists (select 1 from public.subjects where id = (p_input ->> 'subjectId')::uuid and campus_id = private.my_campus()) then
    raise exception 'not_found' using errcode = 'P0001';
  end if;
  if v_kind is null or v_kind not in ('note', 'pyq') or char_length(coalesce(p_input ->> 'examLabel', '')) > 40
     or (v_year is not null and v_year not between 1990 and extract(year from now())::integer + 1) then
    raise exception 'invalid' using errcode = 'P0001';
  end if;
  images := (files -> 0 ->> 'mime') like 'image/%';
  insert into public.notes (campus_id, subject_id, author_id, is_anon, kind, title, file_kind, pages, sem, exam_year, exam_label, unit, rights_confirmed)
  values (private.my_campus(), (p_input ->> 'subjectId')::uuid, uid, v_anon, v_kind, btrim(p_input ->> 'title'),
    case when images then 'Images' else 'PDF' end, case when images then jsonb_array_length(files) else 1 end,
    (p_input ->> 'sem')::integer, v_year, p_input ->> 'examLabel', (p_input ->> 'unit')::integer, true)
  returning id into nid;
  insert into public.note_files (note_id, position, path, size_bytes, mime)
  select nid, i - 1, f ->> 'path', (f ->> 'sizeBytes')::bigint, f ->> 'mime' from jsonb_array_elements(files) with ordinality as x(f, i);
  update private.note_upload_slots set note_id = nid where id = p_folder;
  -- Storage records who uploaded each object. For an anonymous note that link is removed.
  if v_anon then
    update storage.objects set owner = null, owner_id = null where bucket_id = 'notes' and name like p_folder::text || '/%';
  end if;
  return jsonb_build_object('ok', true, 'id', nid);
end $$;

-- ---------------------------------------------------------------------------
-- Timetables
-- ---------------------------------------------------------------------------
create function public.study_my_timetable() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return (select private.study_timetable_json(t) from public.timetable_adoptions a join public.timetables t on t.id = a.timetable_id
          where a.user_id = uid and t.campus_id = private.my_campus());
end $$;

create function public.study_timetables() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user();
  return coalesce((select jsonb_agg(private.study_timetable_json(t) order by t.name) from public.timetables t
    where t.campus_id = private.my_campus() and t.branch = private.study_my_branch()), '[]'::jsonb);
end $$;

create function public.study_adopt_timetable(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); t public.timetables;
begin
  select * into t from public.timetables where id = p_id and campus_id = private.my_campus() and branch = private.study_my_branch();
  if not found then raise exception 'not_found' using errcode = 'P0001'; end if;
  insert into public.timetable_adoptions (user_id, timetable_id) values (uid, p_id)
  on conflict (user_id) do update set timetable_id = excluded.timetable_id;
  return private.study_timetable_json(t);
end $$;

create function public.study_set_timetable_reminders(p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  update public.timetable_adoptions set reminders_on = coalesce(p_on, true) where user_id = uid;
end $$;

-- ---------------------------------------------------------------------------
-- Attendance. The database returns counts; the 75% rule is core attendanceSummary.
-- ---------------------------------------------------------------------------
create function public.study_attendance() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user(); d date := (now() at time zone 'Asia/Kolkata')::date; tt uuid; today jsonb; subs jsonb;
begin
  select timetable_id into tt from public.timetable_adoptions where user_id = uid;
  select coalesce(jsonb_agg(jsonb_build_object('slotId', d::text || ':' || c.id::text, 'subjectId', c.subject_id,
      'label', c.subject || ' · ' || c.starts,
      'mark', (select m.mark from public.attendance_marks m where m.user_id = uid and m.class_id = c.id and m.on_date = d)) order by c.position), '[]'::jsonb)
    into today from public.timetable_classes c
  where c.timetable_id = tt and c.subject_id is not null and c.day = extract(isodow from d)::integer - 1;
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'name', s.short,
      'attended', (select count(*) from public.attendance_marks m where m.user_id = uid and m.subject_id = s.id and m.mark = 'present'),
      'total', (select count(*) from public.attendance_marks m where m.user_id = uid and m.subject_id = s.id)) order by s.code), '[]'::jsonb)
    into subs from public.subjects s
  where s.id in (select c.subject_id from public.timetable_classes c where c.timetable_id = tt
                 union select m.subject_id from public.attendance_marks m where m.user_id = uid);
  return jsonb_build_object('dateLabel', upper(to_char(d, 'Dy FMDD Mon')), 'today', today, 'subjects', subs);
end $$;

create function public.study_mark_attendance(p_slot text, p_mark text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); d date := (now() at time zone 'Asia/Kolkata')::date; c public.timetable_classes;
begin
  if p_mark is null or p_mark not in ('present', 'absent') then raise exception 'invalid' using errcode = 'P0001'; end if;
  -- Only today's classes on the timetable you adopted.
  select cl.* into c from public.timetable_adoptions a join public.timetable_classes cl on cl.timetable_id = a.timetable_id
  where a.user_id = uid and cl.subject_id is not null and cl.day = extract(isodow from d)::integer - 1 and d::text || ':' || cl.id::text = p_slot;
  if not found then raise exception 'not_found' using errcode = 'P0001'; end if;
  insert into public.attendance_marks (user_id, class_id, on_date, subject_id, mark) values (uid, c.id, d, c.subject_id, p_mark)
  on conflict (user_id, class_id, on_date) do update set mark = excluded.mark, subject_id = excluded.subject_id;
  return public.study_attendance();
end $$;

-- ---------------------------------------------------------------------------
-- Deadlines
-- ---------------------------------------------------------------------------
create function public.study_deadlines() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user();
  return coalesce((select jsonb_agg(private.study_deadline_json(d) order by d.due_at) from public.deadlines d
    where d.due_at > now() - interval '1 day' and private.study_deadline_visible(d.id)), '[]'::jsonb);
end $$;

create function public.study_add_deadline(p_type text, p_title text, p_meta text, p_due timestamptz) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_poster(); d public.deadlines; v_title text := btrim(coalesce(p_title, '')); v_meta text := btrim(coalesce(p_meta, ''));
begin
  if private.study_my_branch() is null or private.study_my_year() is null then raise exception 'profile_required' using errcode = 'P0001'; end if;
  if p_type is null or p_type not in ('ASSIGNMENT', 'INTERNAL', 'EXAM', 'FEES') or char_length(v_title) not between 1 and 120
     or char_length(v_meta) > 200 or p_due is null or p_due < now() - interval '1 day' or p_due > now() + interval '2 years' then
    raise exception 'invalid' using errcode = 'P0001';
  end if;
  insert into public.deadlines (campus_id, branch, study_year, type, title, meta, due_at, created_by)
  values (private.my_campus(), private.study_my_branch(), private.study_my_year(), p_type, v_title, v_meta, p_due, uid) returning * into d;
  insert into public.deadline_confirmations (deadline_id, user_id) values (d.id, uid);
  return private.study_deadline_json(d);
end $$;

create function public.study_confirm_deadline(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_poster(); d public.deadlines;
begin
  select * into d from public.deadlines where id = p_id for update;
  if not found or not private.study_deadline_visible(p_id) then raise exception 'not_found' using errcode = 'P0001'; end if;
  delete from public.deadline_confirmations where deadline_id = p_id and user_id = uid;
  if not found then insert into public.deadline_confirmations (deadline_id, user_id) values (p_id, uid); end if;
  return private.study_deadline_json(d);
end $$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------
grant execute on function private.study_note_visible(uuid), private.study_deadline_visible(uuid), private.study_owns_open_slot(text), private.study_can_read_file(text)
to authenticated;

grant execute on function
  public.study_home(), public.study_subjects(), public.study_subject(uuid), public.study_set_my_subject(uuid, boolean),
  public.study_list_notes(uuid, text, text, integer, integer), public.study_note(uuid), public.study_toggle_upvote(uuid),
  public.study_toggle_save(uuid), public.study_saved_notes(), public.study_my_uploads(), public.study_upload_begin(jsonb),
  public.study_upload_finish(uuid, jsonb), public.study_my_timetable(), public.study_timetables(), public.study_adopt_timetable(uuid),
  public.study_set_timetable_reminders(boolean), public.study_attendance(), public.study_mark_attendance(text, text),
  public.study_deadlines(), public.study_add_deadline(text, text, text, timestamptz), public.study_confirm_deadline(uuid)
to authenticated;
