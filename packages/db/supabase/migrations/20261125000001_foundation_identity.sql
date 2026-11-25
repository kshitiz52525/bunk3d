-- Bunk3d foundation + identity + onboarding.
-- Rules: Row Level Security on every table; clients never write tables directly, they call the
-- functions below (security definer, fixed search_path); defaults are locked down, grants are explicit.

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------------
-- Lock down defaults: new tables and functions in public start with no client access.
-- ---------------------------------------------------------------------------
alter default privileges for role postgres in schema public revoke all on tables from anon, authenticated;
alter default privileges for role postgres in schema public revoke all on sequences from anon, authenticated;
alter default privileges for role postgres in schema public revoke execute on functions from public, anon, authenticated;

create schema if not exists private;
grant usage on schema private to authenticated, anon;
alter default privileges for role postgres in schema private revoke execute on functions from public;

-- ---------------------------------------------------------------------------
-- Campuses
-- ---------------------------------------------------------------------------
create table public.campuses (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9-]{2,40}$'),
  short text not null check (char_length(short) between 1 and 6),
  name text not null check (char_length(name) between 2 and 120),
  city text not null,
  verify_method text not null check (verify_method in ('email', 'id')),
  email_domains text[] not null default '{}',
  tint text not null default '#D4FF3A' check (tint ~ '^#[0-9A-Fa-f]{6}$'),
  status text not null default 'waitlist' check (status in ('waitlist', 'live')),
  wave smallint not null default 1 check (wave between 1 and 4),
  seed boolean not null default false,
  created_at timestamptz not null default now(),
  check (verify_method <> 'email' or cardinality(email_domains) > 0)
);
alter table public.campuses enable row level security;
-- Anyone may list live campuses (A3 shows them before sign-in completes).
create policy campuses_read_live on public.campuses for select to anon, authenticated using (status = 'live');
grant select on public.campuses to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Users (private per-user row: onboarding state, verification state, karma)
-- ---------------------------------------------------------------------------
create table public.users (
  id uuid primary key references auth.users (id) on delete cascade,
  campus_id uuid references public.campuses (id),
  verified_status text not null default 'unverified' check (verified_status in ('unverified', 'pending', 'verified', 'rejected')),
  onboarding text not null default 'college' check (onboarding in ('college', 'verify', 'profile', 'interests', 'clubs', 'guidelines', 'done')),
  karma integer not null default 0 check (karma >= 0),
  follow_notices boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.users enable row level security;
-- Only you can read your own row. Karma is private: nobody else ever sees it.
create policy users_read_own on public.users for select to authenticated using (id = (select auth.uid()));
grant select on public.users to authenticated;

-- Date of birth, kept apart and unreadable by clients. Never stored for under-18s.
create table public.user_private (
  user_id uuid primary key references public.users (id) on delete cascade,
  dob date not null
);
alter table public.user_private enable row level security; -- no policies, no grants: functions only

-- ---------------------------------------------------------------------------
-- Staff (console sign-in): one row per staff auth user
-- ---------------------------------------------------------------------------
create table public.staff_members (
  user_id uuid primary key references auth.users (id) on delete cascade,
  name text not null,
  role text not null check (role in ('club_lead', 'club_coordinator', 'college_admin', 'brand_owner', 'brand_member', 'vendor', 'finance', 'finance_approver', 'ops', 'ops_lead')),
  campus_id uuid references public.campuses (id),
  club_id uuid,
  brand_id uuid,
  vendor_id uuid,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.staff_members enable row level security;

-- ---------------------------------------------------------------------------
-- Helpers used by policies (security definer so policies cannot recurse)
-- ---------------------------------------------------------------------------
create function private.my_campus() returns uuid
language sql stable security definer set search_path = '' as $$
  select campus_id from public.users where id = (select auth.uid())
$$;

create function private.is_verified() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select verified_status = 'verified' from public.users where id = (select auth.uid())), false)
$$;

create function private.staff_role() returns text
language sql stable security definer set search_path = '' as $$
  select role from public.staff_members where user_id = (select auth.uid()) and active
$$;

create function private.is_ops() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.staff_role() in ('ops', 'ops_lead'), false)
$$;

create function private.onboarding_rank(s text) returns int
language sql immutable set search_path = '' as $$
  select case s when 'college' then 1 when 'verify' then 2 when 'profile' then 3 when 'interests' then 4 when 'clubs' then 5 when 'guidelines' then 6 when 'done' then 7 else 0 end
$$;

-- Move onboarding forward only; never back.
create function private.advance_onboarding(uid uuid, target text) returns void
language sql security definer set search_path = '' as $$
  update public.users set onboarding = target
  where id = uid and private.onboarding_rank(onboarding) < private.onboarding_rank(target)
$$;

grant execute on function private.my_campus(), private.is_verified(), private.staff_role(), private.is_ops() to authenticated, anon;

create policy staff_read_own on public.staff_members for select to authenticated using (user_id = (select auth.uid()));
create policy staff_ops_read_all on public.staff_members for select to authenticated using (private.is_ops());
grant select on public.staff_members to authenticated;

-- ---------------------------------------------------------------------------
-- Audit log: append only
-- ---------------------------------------------------------------------------
create table public.audit_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  actor_role text,
  action text not null,
  target_kind text,
  target_id text,
  detail jsonb not null default '{}'::jsonb
);
alter table public.audit_log enable row level security;
create policy audit_ops_read on public.audit_log for select to authenticated using (private.is_ops());
grant select on public.audit_log to authenticated;

create function private.audit_block_change() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'audit_log is append only' using errcode = '42501';
end $$;
create trigger audit_log_no_update before update or delete on public.audit_log for each row execute function private.audit_block_change();
create trigger audit_log_no_truncate before truncate on public.audit_log for each statement execute function private.audit_block_change();

create function private.audit(p_action text, p_target_kind text, p_target_id text, p_detail jsonb default '{}'::jsonb) returns void
language sql security definer set search_path = '' as $$
  insert into public.audit_log (actor, actor_role, action, target_kind, target_id, detail)
  values ((select auth.uid()), private.staff_role(), p_action, p_target_kind, p_target_id, p_detail)
$$;

-- ---------------------------------------------------------------------------
-- Profiles (public to your campus). Written only by save_profile / save_interests.
-- ---------------------------------------------------------------------------
create table public.profiles (
  user_id uuid primary key references public.users (id) on delete cascade,
  campus_id uuid not null references public.campuses (id),
  name text not null check (char_length(name) between 2 and 60),
  username text not null check (username ~ '^[a-z0-9._]{3,30}$'),
  degree text not null,
  dept text not null,
  year text not null,
  photo_path text,
  interests text[] not null default '{}',
  goals text[] not null default '{}',
  created_at timestamptz not null default now()
);
create unique index profiles_username_key on public.profiles (lower(username));
create index profiles_campus_idx on public.profiles (campus_id);
alter table public.profiles enable row level security;
create policy profiles_read_own on public.profiles for select to authenticated using (user_id = (select auth.uid()));
create policy profiles_read_campus on public.profiles for select to authenticated using (campus_id = private.my_campus());
grant select on public.profiles to authenticated;

-- ---------------------------------------------------------------------------
-- Waitlist
-- ---------------------------------------------------------------------------
create table public.waitlist_requests (
  user_id uuid not null references public.users (id) on delete cascade,
  college_key text not null,
  college_name text not null check (char_length(college_name) between 2 and 120),
  created_at timestamptz not null default now(),
  primary key (user_id, college_key)
);
alter table public.waitlist_requests enable row level security;
create policy waitlist_read_own on public.waitlist_requests for select to authenticated using (user_id = (select auth.uid()));
grant select on public.waitlist_requests to authenticated;

-- ---------------------------------------------------------------------------
-- Verification (college email codes, student ID photos)
-- ---------------------------------------------------------------------------
create table public.verifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  method text not null check (method in ('email', 'id')),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  id_image_path text,
  reviewer uuid references auth.users (id),
  reviewed_at timestamptz,
  reject_reason text,
  purge_after timestamptz,
  purged_at timestamptz,
  created_at timestamptz not null default now(),
  check (status = 'pending' or reviewed_at is not null),
  check (method <> 'id' or id_image_path is not null or purged_at is not null)
);
create unique index verifications_one_pending on public.verifications (user_id) where status = 'pending' and method = 'id';
create index verifications_purge_idx on public.verifications (purge_after) where purged_at is null and purge_after is not null;
alter table public.verifications enable row level security;
create policy verifications_read_own on public.verifications for select to authenticated using (user_id = (select auth.uid()));
create policy verifications_ops_read on public.verifications for select to authenticated using (private.is_ops());
-- The ID image path is never readable by clients, not even by ops (ops get a short-lived signed URL from a function).
grant select (id, user_id, method, status, reviewer, reviewed_at, reject_reason, purge_after, purged_at, created_at) on public.verifications to authenticated;

create table private.email_verifications (
  user_id uuid primary key references public.users (id) on delete cascade,
  email text not null,
  code_hash text not null,
  expires_at timestamptz not null,
  attempts integer not null default 0,
  sends integer not null default 1,
  window_started timestamptz not null default now(),
  created_at timestamptz not null default now()
);
create table private.verified_emails (
  email text primary key,
  user_id uuid not null references public.users (id) on delete cascade,
  verified_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Clubs (read by your campus; joined through functions)
-- ---------------------------------------------------------------------------
create table public.clubs (
  id uuid primary key default gen_random_uuid(),
  campus_id uuid not null references public.campuses (id) on delete cascade,
  slug text not null check (slug ~ '^[a-z0-9-]{2,40}$'),
  short text not null check (char_length(short) between 1 and 6),
  name text not null,
  category text not null,
  join_mode text not null default 'open' check (join_mode in ('open', 'approval')),
  tint text not null default '#D4FF3A' check (tint ~ '^#[0-9A-Fa-f]{6}$'),
  official boolean not null default true,
  seed boolean not null default false,
  created_at timestamptz not null default now(),
  unique (campus_id, slug)
);
alter table public.clubs enable row level security;
create policy clubs_read_campus on public.clubs for select to authenticated using (campus_id = private.my_campus());
grant select on public.clubs to authenticated;

create table public.club_members (
  club_id uuid not null references public.clubs (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  role text not null default 'member' check (role in ('lead', 'coordinator', 'member')),
  state text not null default 'joined' check (state in ('joined', 'pending')),
  joined_at timestamptz not null default now(),
  primary key (club_id, user_id)
);
create index club_members_user_idx on public.club_members (user_id);
alter table public.club_members enable row level security;
create policy club_members_read_own on public.club_members for select to authenticated using (user_id = (select auth.uid()));
grant select on public.club_members to authenticated;

-- ---------------------------------------------------------------------------
-- New auth user -> student row (staff accounts are flagged in app_metadata and skipped)
-- ---------------------------------------------------------------------------
create function private.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(new.raw_app_meta_data ->> 'staff', 'false') = 'true' then
    return new;
  end if;
  insert into public.users (id) values (new.id) on conflict do nothing;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function private.handle_new_user();

-- ---------------------------------------------------------------------------
-- Storage: private bucket for student ID photos. Upload into your own folder only; nobody can list or read.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('id-photos', 'id-photos', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create policy id_photos_upload_own on storage.objects for insert to authenticated
  with check (bucket_id = 'id-photos' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- ---------------------------------------------------------------------------
-- Functions (the only write path for clients)
-- ---------------------------------------------------------------------------
create function public.select_campus(p_campus uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); cur public.users; c public.campuses;
begin
  if uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into c from public.campuses where id = p_campus and status = 'live';
  if not found then raise exception 'campus_not_live' using errcode = 'P0001'; end if;
  select * into cur from public.users where id = uid;
  if cur.verified_status = 'verified' and cur.campus_id is distinct from p_campus then
    raise exception 'campus_locked' using errcode = 'P0001';
  end if;
  update public.users set campus_id = p_campus where id = uid;
  perform private.advance_onboarding(uid, 'verify');
end $$;

create function public.request_waitlist(p_college text) returns table (college text, count integer, target integer)
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); k text := lower(regexp_replace(btrim(p_college), '\s+', ' ', 'g')); n text := btrim(p_college);
begin
  if uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if char_length(n) < 2 or char_length(n) > 120 then raise exception 'invalid_college' using errcode = 'P0001'; end if;
  insert into public.waitlist_requests (user_id, college_key, college_name) values (uid, k, n) on conflict do nothing;
  return query select n, (select count(*)::integer from public.waitlist_requests w where w.college_key = k), 25;
end $$;

create function public.is_username_free(p_username text) returns boolean
language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null
    and lower(p_username) ~ '^[a-z0-9._]{3,30}$'
    and lower(p_username) not in ('admin', 'administrator', 'bunk3d', 'support', 'help', 'mod', 'moderator', 'official', 'staff', 'ops', 'root', 'system')
    and not exists (select 1 from public.profiles where lower(username) = lower(p_username))
$$;

-- Returns 'ok' | 'underage' | 'invalid' | 'taken'. Under 18: everything entered is deleted and the DOB is never stored.
create function public.save_profile(p_name text, p_username text, p_degree text, p_dept text, p_year text, p_dob text) returns text
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); m text[]; d date; cid uuid; today date := (now() at time zone 'Asia/Kolkata')::date;
begin
  if uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  m := regexp_match(regexp_replace(coalesce(p_dob, ''), '\s', '', 'g'), '^(\d{1,2})/(\d{1,2})/(\d{4})$');
  if m is null then return 'invalid'; end if;
  begin
    d := make_date(m[3]::int, m[2]::int, m[1]::int);
  exception when others then
    return 'invalid';
  end;
  if d < date '1900-01-01' or d > today then return 'invalid'; end if;

  if extract(year from age(today, d)) < 18 then
    delete from public.profiles where user_id = uid;
    delete from public.user_private where user_id = uid;
    return 'underage';
  end if;

  select campus_id into cid from public.users where id = uid;
  if cid is null then raise exception 'campus_required' using errcode = 'P0001'; end if;
  p_name := btrim(coalesce(p_name, ''));
  p_username := lower(btrim(coalesce(p_username, '')));
  if char_length(p_name) < 2 or char_length(p_name) > 60 then return 'invalid'; end if;
  if coalesce(p_degree, '') = '' or coalesce(p_dept, '') = '' or coalesce(p_year, '') = '' then return 'invalid'; end if;
  if p_username !~ '^[a-z0-9._]{3,30}$' then return 'invalid'; end if;
  if p_username in ('admin', 'administrator', 'bunk3d', 'support', 'help', 'mod', 'moderator', 'official', 'staff', 'ops', 'root', 'system') then return 'taken'; end if;
  if exists (select 1 from public.profiles where lower(username) = p_username and user_id <> uid) then return 'taken'; end if;

  insert into public.profiles (user_id, campus_id, name, username, degree, dept, year)
  values (uid, cid, p_name, p_username, p_degree, p_dept, p_year)
  on conflict (user_id) do update set campus_id = excluded.campus_id, name = excluded.name, username = excluded.username,
    degree = excluded.degree, dept = excluded.dept, year = excluded.year;
  insert into public.user_private (user_id, dob) values (uid, d) on conflict (user_id) do update set dob = excluded.dob;
  perform private.advance_onboarding(uid, 'interests');
  return 'ok';
end $$;

-- Interests 3-10 and goals 1-4, from the fixed lists in A7. Raises 'invalid_selection' otherwise.
create function public.save_interests(p_interests text[], p_goals text[]) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid());
  allowed_i text[] := array['Coding','Design','Startups','Cricket','Football','Gaming','Music','Dance','Memes','Photography','Fitness','Anime','Debate','Films'];
  allowed_g text[] := array['Find notes','Make friends','Join clubs','Go to events','Hackathon teams','Just vibe'];
begin
  if uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if cardinality(p_interests) not between 3 and 10 or cardinality(p_goals) not between 1 and 4
     or (select count(distinct x) from unnest(p_interests) x) <> cardinality(p_interests)
     or (select count(distinct x) from unnest(p_goals) x) <> cardinality(p_goals)
     or not (p_interests <@ allowed_i) or not (p_goals <@ allowed_g) then
    raise exception 'invalid_selection' using errcode = 'P0001';
  end if;
  update public.profiles set interests = p_interests, goals = p_goals where user_id = uid;
  if not found then raise exception 'profile_required' using errcode = 'P0001'; end if;
  perform private.advance_onboarding(uid, 'clubs');
end $$;

create function public.list_my_campus_clubs() returns table (id uuid, short text, name text, category text, members integer, join_mode text, tint text, official boolean)
language sql stable security definer set search_path = '' as $$
  select c.id, c.short, c.name, c.category,
         (select count(*)::integer from public.club_members m where m.club_id = c.id and m.state = 'joined'),
         c.join_mode, c.tint, c.official
  from public.clubs c where c.campus_id = private.my_campus() order by c.name
$$;

-- Returns 'joined' | 'pending' | 'none'. Open clubs join at once; approval clubs wait for a lead.
create function public.set_club_membership(p_club uuid, p_join boolean) returns text
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); c public.clubs; cur public.club_members; st text;
begin
  if uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into c from public.clubs where id = p_club and campus_id = private.my_campus();
  if not found then raise exception 'club_not_found' using errcode = 'P0001'; end if;
  select * into cur from public.club_members where club_id = p_club and user_id = uid;
  if p_join then
    st := case when c.join_mode = 'approval' then 'pending' else 'joined' end;
    insert into public.club_members (club_id, user_id, state) values (p_club, uid, st)
    on conflict (club_id, user_id) do nothing;
    return coalesce(cur.state, st);
  end if;
  if cur.role = 'lead' then raise exception 'lead_cannot_leave' using errcode = 'P0001'; end if;
  delete from public.club_members where club_id = p_club and user_id = uid;
  return 'none';
end $$;

create function public.set_follow_notices(p_follow boolean) returns void
language sql security definer set search_path = '' as $$
  update public.users set follow_notices = p_follow where id = (select auth.uid())
$$;

create function public.accept_guidelines() returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not exists (select 1 from public.profiles where user_id = uid) then raise exception 'profile_required' using errcode = 'P0001'; end if;
  perform private.advance_onboarding(uid, 'done');
end $$;

-- ID path: the app uploads to id-photos/<uid>/..., then calls this with the object path.
create function public.submit_id_verification(p_path text) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if p_path is null or split_part(p_path, '/', 1) <> uid::text or char_length(p_path) > 300 then
    raise exception 'invalid_path' using errcode = 'P0001';
  end if;
  if (select verified_status from public.users where id = uid) = 'verified' then
    raise exception 'already_verified' using errcode = 'P0001';
  end if;
  insert into public.verifications (user_id, method, id_image_path) values (uid, 'id', p_path)
  on conflict (user_id) where status = 'pending' and method = 'id' do update set id_image_path = excluded.id_image_path, created_at = now();
  update public.users set verified_status = 'pending' where id = uid;
  perform private.advance_onboarding(uid, 'profile');
end $$;

-- Email path. Called by the send-code Edge Function with the service role, never by the app.
-- Rate limited to 5 sends an hour; the code is stored hashed and expires in 10 minutes.
create function public.start_email_verification(p_user uuid, p_local text, p_code text) returns text
language plpgsql security definer set search_path = '' as $$
declare c public.campuses; mail text; row_ private.email_verifications;
begin
  select ca.* into c from public.users u join public.campuses ca on ca.id = u.campus_id where u.id = p_user;
  if not found or c.verify_method <> 'email' then raise exception 'email_not_available' using errcode = 'P0001'; end if;
  if p_local !~ '^[A-Za-z0-9._%+-]{1,64}$' then raise exception 'invalid_email' using errcode = 'P0001'; end if;
  mail := lower(p_local || '@' || c.email_domains[1]);
  select * into row_ from private.email_verifications where user_id = p_user;
  if found and row_.window_started > now() - interval '1 hour' and row_.sends >= 5 then
    raise exception 'rate_limited' using errcode = 'P0001';
  end if;
  insert into private.email_verifications (user_id, email, code_hash, expires_at)
  values (p_user, mail, extensions.crypt(p_code, extensions.gen_salt('bf')), now() + interval '10 minutes')
  on conflict (user_id) do update set
    email = excluded.email, code_hash = excluded.code_hash, expires_at = excluded.expires_at, attempts = 0,
    sends = case when private.email_verifications.window_started > now() - interval '1 hour' then private.email_verifications.sends + 1 else 1 end,
    window_started = case when private.email_verifications.window_started > now() - interval '1 hour' then private.email_verifications.window_started else now() end;
  return mail;
end $$;

-- Returns 'ok' | 'wrong' | 'expired' | 'locked' | 'email_in_use'. 4 wrong codes lock this code.
create function public.verify_email_code(p_code text) returns text
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); r private.email_verifications;
begin
  if uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into r from private.email_verifications where user_id = uid for update;
  if not found or r.expires_at < now() then return 'expired'; end if;
  if r.attempts >= 4 then return 'locked'; end if;
  if extensions.crypt(coalesce(p_code, ''), r.code_hash) <> r.code_hash then
    update private.email_verifications set attempts = attempts + 1 where user_id = uid;
    return 'wrong';
  end if;
  if exists (select 1 from private.verified_emails where email = r.email and user_id <> uid) then
    return 'email_in_use';
  end if;
  insert into private.verified_emails (email, user_id) values (r.email, uid) on conflict do nothing;
  insert into public.verifications (user_id, method, status, reviewed_at) values (uid, 'email', 'approved', now());
  update public.users set verified_status = 'verified' where id = uid;
  perform private.advance_onboarding(uid, 'profile');
  delete from private.email_verifications where user_id = uid;
  return 'ok';
end $$;

-- Ops: approve or reject an ID. Sets the 30-day deletion clock for the photo.
create function public.ops_decide_verification(p_verification uuid, p_approve boolean, p_reason text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.verifications;
begin
  if not private.is_ops() then raise exception 'forbidden' using errcode = '42501'; end if;
  if not p_approve and coalesce(btrim(p_reason), '') = '' then raise exception 'reason_required' using errcode = 'P0001'; end if;
  select * into v from public.verifications where id = p_verification and status = 'pending' and method = 'id' for update;
  if not found then raise exception 'not_pending' using errcode = 'P0001'; end if;
  update public.verifications set
    status = case when p_approve then 'approved' else 'rejected' end,
    reviewer = (select auth.uid()), reviewed_at = now(),
    reject_reason = case when p_approve then null else btrim(p_reason) end,
    purge_after = now() + interval '30 days'
  where id = p_verification;
  update public.users set verified_status = case when p_approve then 'verified' else 'rejected' end where id = v.user_id;
  perform private.audit(case when p_approve then 'verification.approve' else 'verification.reject' end, 'verification', p_verification::text,
                        jsonb_build_object('user', v.user_id));
end $$;

-- Service role (the purge Edge Function): which ID photos are 30 days past review.
create function public.id_photos_due_for_purge() returns table (verification_id uuid, path text)
language sql stable security definer set search_path = '' as $$
  select id, id_image_path from public.verifications
  where purged_at is null and id_image_path is not null and purge_after is not null and purge_after <= now()
$$;
create function public.mark_id_photo_purged(p_verification uuid) returns void
language sql security definer set search_path = '' as $$
  update public.verifications set id_image_path = null, purged_at = now() where id = p_verification
$$;

-- ---------------------------------------------------------------------------
-- Explicit grants. Everything else stays locked.
-- ---------------------------------------------------------------------------
grant execute on function
  public.select_campus(uuid), public.request_waitlist(text), public.is_username_free(text), public.save_profile(text, text, text, text, text, text),
  public.save_interests(text[], text[]), public.list_my_campus_clubs(), public.set_club_membership(uuid, boolean),
  public.set_follow_notices(boolean), public.accept_guidelines(), public.submit_id_verification(text), public.verify_email_code(text),
  public.ops_decide_verification(uuid, boolean, text)
to authenticated;
grant execute on function
  public.start_email_verification(uuid, text, text), public.id_photos_due_for_purge(), public.mark_id_photo_purged(uuid)
to service_role;
