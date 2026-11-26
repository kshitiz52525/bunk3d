-- The Crew: club pages, posts as the club, members and roles, channels and club chat, tasks, side quests, clout.
-- Every table has Row Level Security. Clients read and write through the functions below; the only direct
-- grants are the two tables Supabase Realtime needs (live_signals, club_channels).

-- ---------------------------------------------------------------------------
-- Shared bits of the crew and dm domains
-- ---------------------------------------------------------------------------
create function private.crew_ms(ts timestamptz) returns bigint
language sql immutable set search_path = '' as $$ select floor(extract(epoch from ts) * 1000)::bigint $$;

create function private.crew_initials(p_name text, p_max integer default 2) returns text
language sql immutable set search_path = '' as $$
  select coalesce(upper(string_agg(left(w, 1), '' order by n)), '')
  from regexp_split_to_table(btrim(replace(coalesce(p_name, ''), '.', '')), '\s+') with ordinality as s(w, n)
  where w <> '' and n <= p_max
$$;

-- Student or console staff, by name. Never phone or email.
create function private.crew_person_name(uid uuid) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce((select name from public.profiles where user_id = uid),
                  (select name from public.staff_members where user_id = uid),
                  'Student')
$$;

-- Signed in, verified, and not banned. A mute (strike 2) does not stop this; posting checks use require_poster.
create function private.crew_require_verified() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  if not private.is_verified() then raise exception 'verify_required' using errcode = 'P0001'; end if;
  if private.restriction(uid) = 'banned' then raise exception 'restricted' using errcode = 'P0001'; end if;
  return uid;
end $$;

-- "Something changed for you" counters. Realtime sends only these (and club_channels): no content travels over it.
create table public.live_signals (
  user_id uuid not null references auth.users (id) on delete cascade,
  topic text not null check (topic in ('crew', 'dm')),
  rev bigint not null default 1,
  at timestamptz not null default now(),
  primary key (user_id, topic)
);
alter table public.live_signals enable row level security;
create policy live_signals_read_own on public.live_signals for select to authenticated using (user_id = (select auth.uid()));
grant select on public.live_signals to authenticated;

create function private.crew_signal(p_user uuid, p_topic text) returns void
language sql security definer set search_path = '' as $$
  insert into public.live_signals as s (user_id, topic) select p_user, p_topic where p_user is not null
  on conflict (user_id, topic) do update set rev = s.rev + 1, at = clock_timestamp()
$$;

-- ---------------------------------------------------------------------------
-- Stubs other domains replace
-- ---------------------------------------------------------------------------
-- The Hustle migration will `create or replace` this with the real lifetime earnings.
create function private.lifetime_earned(uid uuid) returns bigint
language sql stable security definer set search_path = '' as $$ select 0::bigint $$;

-- The club's events, from What's Poppin' (20261126000210). Returns nothing if that table is not there, so this
-- migration does not depend on it.
create function private.club_events(p_club uuid) returns table (id text, title text, starts_at timestamptz, ends_at timestamptz, going integer, seed boolean)
language plpgsql stable security definer set search_path = '' as $$
begin
  if to_regclass('public.events') is null or to_regclass('public.tickets') is null then return; end if;
  return query execute
    'select e.id::text, e.title, e.starts_at, e.ends_at,
            (select count(*)::integer from public.tickets t where t.event_id = e.id and t.status in (''valid'', ''used'')), e.seed
     from public.events e where e.host_club_id = $1 and e.cancelled_at is null' using p_club;
end $$;

-- ---------------------------------------------------------------------------
-- Clubs and membership (tables from the identity migration)
-- ---------------------------------------------------------------------------
alter table public.clubs add column about text not null default '' check (char_length(about) <= 2000);
alter table public.club_members add column chat_muted boolean not null default false;

-- The caller's admin role in a club: a verified student lead/coordinator, or the club's console staff account.
create function private.club_admin_role(p_club uuid) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select m.role from public.club_members m join public.users u on u.id = m.user_id
      where m.club_id = p_club and m.user_id = (select auth.uid()) and m.state = 'joined'
        and m.role in ('lead', 'coordinator') and u.verified_status = 'verified'),
    (select case s.role when 'club_lead' then 'lead' else 'coordinator' end from public.staff_members s
      where s.user_id = (select auth.uid()) and s.active and s.club_id = p_club and s.role in ('club_lead', 'club_coordinator')))
$$;

create function private.require_club_admin(p_club uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); r text;
begin
  if uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  r := private.club_admin_role(p_club);
  if r is null then raise exception 'forbidden' using errcode = '42501'; end if;
  if private.restriction(uid) in ('banned', 'removed') then raise exception 'restricted' using errcode = 'P0001'; end if;
  return r;
end $$;

-- A club page is visible to its own campus and to its own console staff.
create function private.require_club(p_club uuid) returns public.clubs
language plpgsql stable security definer set search_path = '' as $$
declare c public.clubs;
begin
  if (select auth.uid()) is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into c from public.clubs where id = p_club and (campus_id = private.my_campus() or private.club_admin_role(p_club) is not null);
  if not found then raise exception 'Club not found' using errcode = 'P0001'; end if;
  return c;
end $$;

-- May read the club's chat: a verified joined member, or a club admin. Nobody else, including ops and college admins.
create function private.can_read_club_chat(p_club uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.club_admin_role(p_club) is not null or exists (
    select 1 from public.club_members m join public.users u on u.id = m.user_id
    where m.club_id = p_club and m.user_id = (select auth.uid()) and m.state = 'joined' and u.verified_status = 'verified')
$$;

create function private.club_summary(c public.clubs) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  return (select jsonb_strip_nulls(jsonb_build_object(
    'id', c.id, 'short', c.short, 'name', c.name, 'category', c.category, 'join', c.join_mode, 'tint', c.tint,
    'members', (select count(*) from public.club_members x where x.club_id = c.id and x.state = 'joined'),
    'verified', c.official,
    'state', coalesce(m.state, 'none'),
    'role', case when m.state = 'joined' then m.role end,
    'newCount', case when private.club_admin_role(c.id) is not null then nullif(
        (select count(*) from public.club_members x where x.club_id = c.id and x.state = 'pending')
      + (select count(*) from public.club_tasks t where t.club_id = c.id and t.status = 'review'), 0) end,
    'seed', case when c.seed then true end))
  from (select 1) one
  left join public.club_members m on m.club_id = c.id and m.user_id = (select auth.uid()));
end $$;

-- ---------------------------------------------------------------------------
-- Club posts: always named (the club plus the human), never anonymous
-- ---------------------------------------------------------------------------
create table public.club_posts (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs (id) on delete cascade,
  body text not null check (char_length(btrim(body)) between 1 and 4000),
  event_id text,
  posted_by uuid references auth.users (id) on delete set null,
  posted_by_name text not null check (char_length(posted_by_name) >= 1),
  posted_by_role text not null check (posted_by_role in ('lead', 'coordinator')),
  seed boolean not null default false,
  created_at timestamptz not null default clock_timestamp()
);
create index club_posts_club_idx on public.club_posts (club_id, created_at desc);
alter table public.club_posts enable row level security; -- functions only

-- ---------------------------------------------------------------------------
-- Channels and club chat
-- ---------------------------------------------------------------------------
create table public.club_channels (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs (id) on delete cascade,
  slug text not null check (slug ~ '^[a-z0-9]([a-z0-9-]{0,38}[a-z0-9])?$'),
  admin_only boolean not null default false,
  pinned_text text check (char_length(pinned_text) <= 500),
  pinned_by text,
  last_message_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  unique (club_id, slug)
);
alter table public.club_channels enable row level security;
create policy club_channels_read_members on public.club_channels for select to authenticated using (private.can_read_club_chat(club_id));
grant select on public.club_channels to authenticated;

create table public.club_messages (
  id uuid primary key default gen_random_uuid(),
  channel_id uuid not null references public.club_channels (id) on delete cascade,
  sender_id uuid not null references public.users (id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default clock_timestamp()
);
create index club_messages_channel_idx on public.club_messages (channel_id, created_at desc);
alter table public.club_messages enable row level security; -- functions only

create table public.club_channel_reads (
  channel_id uuid not null references public.club_channels (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  last_read_at timestamptz,
  /** The caller has posted here, so the channel shows in their DM list. */
  posted boolean not null default false,
  primary key (channel_id, user_id)
);
alter table public.club_channel_reads enable row level security; -- functions only

create function private.club_default_channel() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.club_channels (club_id, slug) values (new.id, 'general') on conflict do nothing;
  return new;
end $$;
create trigger clubs_default_channel after insert on public.clubs for each row execute function private.club_default_channel();
insert into public.club_channels (club_id, slug) select id, 'general' from public.clubs on conflict do nothing;

-- ---------------------------------------------------------------------------
-- Tasks
-- ---------------------------------------------------------------------------
create table public.club_tasks (
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs (id) on delete cascade,
  assignee_id uuid not null references public.users (id) on delete cascade,
  created_by uuid references auth.users (id) on delete set null,
  from_name text not null,
  reviewer_name text not null,
  title text not null check (char_length(btrim(title)) between 1 and 140),
  deliverables text[] not null default '{}',
  shift text,
  status text not null default 'assigned' check (status in ('assigned', 'accepted', 'working', 'review', 'revision', 'approved')),
  due_at timestamptz not null,
  reward_kind text not null check (reward_kind in ('xp', 'certificate', 'paid')),
  xp integer check (xp between 1 and 500),
  -- Paid tasks: the take-home breakdown is computed by the database and locked at assignment. Integer paise.
  pay_paise bigint check (pay_paise between 100 and 100000000),
  fee_rate_bp integer,
  waived_paise bigint,
  fee_paise bigint,
  gst_paise bigint,
  take_home_paise bigint,
  gig_id uuid, -- the linked gig (The Hustle); no foreign key here
  revision_by text,
  revision_text text,
  attachments text[] not null default '{}',
  accepted_at timestamptz,
  submitted_at timestamptz,
  approved_at timestamptz,
  seed boolean not null default false,
  created_at timestamptz not null default clock_timestamp(),
  check ((reward_kind = 'xp') = (xp is not null)),
  check ((reward_kind = 'paid') = (pay_paise is not null and take_home_paise is not null and gig_id is not null))
);
create index club_tasks_assignee_idx on public.club_tasks (assignee_id, due_at);
create index club_tasks_club_idx on public.club_tasks (club_id, status);
alter table public.club_tasks enable row level security; -- functions only

create table public.club_task_questions (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references public.club_tasks (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  body text not null check (char_length(body) between 1 and 1000),
  created_at timestamptz not null default clock_timestamp()
);
alter table public.club_task_questions enable row level security; -- functions only

-- Mirrors nextTaskStatus in @bunk3d/core.
create function private.next_task_status(p_status text, p_action text) returns text
language sql immutable set search_path = '' as $$
  select case
    when p_status = 'assigned' and p_action = 'accept' then 'accepted'
    when p_status = 'accepted' and p_action = 'start' then 'working'
    when p_status = 'working' and p_action = 'submit' then 'review'
    when p_status = 'review' and p_action = 'approve' then 'approved'
    when p_status = 'review' and p_action = 'request_revision' then 'revision'
    when p_status = 'revision' and p_action = 'submit' then 'review'
  end
$$;

create function private.task_json(t public.club_tasks) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', t.id, 'clubId', t.club_id, 'clubShort', c.short, 'clubName', c.name, 'tint', c.tint,
    'from', t.from_name, 'title', t.title, 'status', t.status, 'dueMs', private.crew_ms(t.due_at),
    'reward', case t.reward_kind
      when 'xp' then jsonb_build_object('kind', 'xp', 'xp', t.xp)
      when 'certificate' then jsonb_build_object('kind', 'certificate')
      else jsonb_build_object('kind', 'paid', 'payPaise', t.pay_paise, 'gigId', t.gig_id, 'takeHome', jsonb_build_object(
        'payPaise', t.pay_paise, 'feeRateBp', t.fee_rate_bp, 'waivedPaise', t.waived_paise,
        'feePaise', t.fee_paise, 'gstPaise', t.gst_paise, 'takeHomePaise', t.take_home_paise)) end,
    'shift', t.shift, 'reviewer', t.reviewer_name, 'deliverables', to_jsonb(t.deliverables),
    'revisionNote', case when t.revision_text is not null then jsonb_build_object('by', t.revision_by, 'text', t.revision_text) end,
    'attachments', to_jsonb(t.attachments),
    'allowed', coalesce((select jsonb_agg(a order by o) from unnest(array['accept', 'start', 'submit']) with ordinality u(a, o)
                          where t.assignee_id = (select auth.uid()) and private.next_task_status(t.status, a) is not null), '[]'::jsonb),
    'seed', case when t.seed then true end))
  from public.clubs c where c.id = t.club_id
$$;

-- ---------------------------------------------------------------------------
-- Side quests, club XP, clout (clubs only; people are never ranked)
-- ---------------------------------------------------------------------------
create table public.quests (
  id uuid primary key default gen_random_uuid(),
  scope text not null check (scope in ('campus', 'inter_college')),
  campus_id uuid references public.campuses (id) on delete cascade,
  title text not null,
  rule text not null,
  xp integer not null check (xp between 1 and 5000),
  target integer check (target > 0),
  ends_at timestamptz not null,
  seed boolean not null default false,
  created_at timestamptz not null default now(),
  check ((scope = 'campus') = (campus_id is not null))
);
alter table public.quests enable row level security; -- functions only

create table public.quest_entries (
  quest_id uuid not null references public.quests (id) on delete cascade,
  club_id uuid not null references public.clubs (id) on delete cascade,
  enrolled_by uuid references public.users (id) on delete set null,
  progress integer not null default 0 check (progress >= 0),
  submitted_at timestamptz,
  approved_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  primary key (quest_id, club_id)
);
alter table public.quest_entries enable row level security; -- functions only

create table public.club_xp (
  id bigint generated always as identity primary key,
  club_id uuid not null references public.clubs (id) on delete cascade,
  source_kind text not null check (source_kind in ('task', 'quest')),
  source_id uuid not null,
  xp integer not null check (xp > 0),
  at timestamptz not null default now(),
  unique (club_id, source_kind, source_id)
);
create index club_xp_club_idx on public.club_xp (club_id, at);
alter table public.club_xp enable row level security; -- functions only

-- ---------------------------------------------------------------------------
-- C1 / C2
-- ---------------------------------------------------------------------------
create function public.crew_list_clubs(p_filter text default 'All') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user(); mine jsonb; discover jsonb;
begin
  select coalesce(jsonb_agg(private.club_summary(c) order by (m.state = 'pending'), m.joined_at, c.name), '[]'::jsonb) into mine
  from public.clubs c join public.club_members m on m.club_id = c.id and m.user_id = uid
  where c.campus_id = private.my_campus();
  select coalesce(jsonb_agg(private.club_summary(c) order by c.name), '[]'::jsonb) into discover
  from public.clubs c
  where c.campus_id = private.my_campus()
    and (p_filter = 'All' or c.category = p_filter)
    and not exists (select 1 from public.club_members m where m.club_id = c.id and m.user_id = uid and m.state = 'joined');
  return jsonb_build_object('mine', mine, 'discover', discover,
    'openTaskCount', (select count(*) from public.club_tasks where assignee_id = uid and status <> 'approved'));
end $$;

create function public.crew_get_club(p_club uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c public.clubs := private.require_club(p_club);
begin
  return private.club_summary(c) || jsonb_build_object(
    'about', c.about,
    'eventCount', (select count(*) from private.club_events(c.id)),
    'adminCount', (select count(*) from public.club_members m where m.club_id = c.id and m.state = 'joined' and m.role in ('lead', 'coordinator')));
end $$;

-- Verified students only. Open clubs join at once; approval clubs wait for a lead.
create function public.crew_join_club(p_club uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.crew_require_verified(); st text; a record;
begin
  st := public.set_club_membership(p_club, true);
  perform private.crew_signal(uid, 'crew');
  if st = 'pending' then
    for a in select user_id from public.club_members where club_id = p_club and state = 'joined' and role in ('lead', 'coordinator') loop
      perform private.crew_signal(a.user_id, 'crew');
    end loop;
  end if;
  return st;
end $$;

create function public.crew_list_posts(p_club uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c public.clubs := private.require_club(p_club); uid uuid := (select auth.uid());
begin
  return coalesce((
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
      'id', p.id, 'clubId', p.club_id, 'body', p.body, 'atMs', private.crew_ms(p.created_at),
      'postedBy', jsonb_build_object('id', coalesce(p.posted_by::text, ''), 'name', p.posted_by_name, 'role', p.posted_by_role),
      'event', (select jsonb_build_object('id', e.id, 'title', e.title, 'dateMs', private.crew_ms(e.starts_at)) from private.club_events(c.id) e where e.id = p.event_id limit 1),
      'seed', case when p.seed then true end)) order by p.created_at desc)
    from (select * from public.club_posts x where x.club_id = c.id
            and (x.posted_by is null or not private.blocked_between(uid, x.posted_by))
          order by x.created_at desc limit 100) p), '[]'::jsonb);
end $$;

create function public.crew_list_events(p_club uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c public.clubs := private.require_club(p_club);
begin
  return coalesce((
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', e.id, 'title', e.title, 'startsAtMs', private.crew_ms(e.starts_at), 'going', e.going,
      'seed', case when e.seed then true end)) order by e.starts_at)
    from private.club_events(c.id) e where e.ends_at > now()), '[]'::jsonb);
end $$;

create function private.members_json(p_club uuid, p_hide_blocked boolean) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
      'userId', m.user_id, 'name', p.name, 'initials', private.crew_initials(p.name), 'role', m.role,
      'joinedAtMs', private.crew_ms(m.joined_at), 'seed', case when c.seed then true end))
    order by array_position(array['lead', 'coordinator', 'member'], m.role), m.joined_at, p.name), '[]'::jsonb)
  from public.club_members m
  join public.profiles p on p.user_id = m.user_id
  join public.clubs c on c.id = m.club_id
  where m.club_id = p_club and m.state = 'joined'
    and (not p_hide_blocked or not private.blocked_between((select auth.uid()), m.user_id))
$$;

create function public.crew_list_members(p_club uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c public.clubs := private.require_club(p_club);
begin
  return private.members_json(c.id, true);
end $$;

-- ---------------------------------------------------------------------------
-- C4 / C5: tasks
-- ---------------------------------------------------------------------------
create function public.crew_list_tasks(p_filter text default 'Open') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object('key', g.key, 'label', g.label, 'items', g.items) order by g.ord)
    from (
      select k.ord, k.key, k.label, jsonb_agg(private.task_json(t) - array['shift', 'reviewer', 'deliverables', 'revisionNote', 'attachments', 'allowed'] order by t.due_at, t.created_at) as items
      from public.club_tasks t
      join (values (1, 'this_week', 'DUE THIS WEEK'), (2, 'next_week', 'NEXT WEEK'), (3, 'done', 'DONE')) k(ord, key, label)
        on k.key = case when t.status = 'approved' then 'done' when t.due_at - now() < interval '7 days' then 'this_week' else 'next_week' end
      where t.assignee_id = uid
        and case p_filter when 'Open' then t.status <> 'approved' when 'Paid' then t.reward_kind = 'paid' when 'Done' then t.status = 'approved' else false end
      group by k.ord, k.key, k.label) g), '[]'::jsonb);
end $$;

create function public.crew_get_task(p_task uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare t public.club_tasks;
begin
  if (select auth.uid()) is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into t from public.club_tasks where id = p_task;
  if not found or (t.assignee_id <> (select auth.uid()) and private.club_admin_role(t.club_id) is null) then
    raise exception 'Task not found' using errcode = 'P0001';
  end if;
  return private.task_json(t);
end $$;

create function private.signal_club_admins(p_club uuid, p_topic text) returns void
language plpgsql security definer set search_path = '' as $$
declare a record;
begin
  for a in select user_id from public.club_members where club_id = p_club and state = 'joined' and role in ('lead', 'coordinator')
           union select user_id from public.staff_members where club_id = p_club and active and role in ('club_lead', 'club_coordinator') loop
    perform private.crew_signal(a.user_id, p_topic);
  end loop;
end $$;

-- Assignee only: accept -> start -> submit (and resubmit after a revision).
create function public.crew_advance_task(p_task uuid, p_action text, p_attachment text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.crew_require_verified(); t public.club_tasks; nxt text; att text := btrim(coalesce(p_attachment, ''));
begin
  select * into t from public.club_tasks where id = p_task and assignee_id = uid for update;
  if not found then raise exception 'Task not found' using errcode = 'P0001'; end if;
  nxt := case when p_action in ('accept', 'start', 'submit') then private.next_task_status(t.status, p_action) end;
  if nxt is null then raise exception 'That step is not available for this task.' using errcode = 'P0001'; end if;
  if char_length(att) > 200 or (att <> '' and cardinality(t.attachments) >= 10) then raise exception 'invalid_attachment' using errcode = 'P0001'; end if;
  update public.club_tasks set
    status = nxt,
    accepted_at = case when p_action = 'accept' then clock_timestamp() else accepted_at end,
    submitted_at = case when p_action = 'submit' then clock_timestamp() else submitted_at end,
    revision_by = case when p_action = 'submit' then null else revision_by end,
    revision_text = case when p_action = 'submit' then null else revision_text end,
    attachments = case when p_action = 'submit' and att <> '' then attachments || att else attachments end
  where id = p_task returning * into t;
  perform private.crew_signal(uid, 'crew');
  perform private.signal_club_admins(t.club_id, 'crew');
  return private.task_json(t);
end $$;

create function public.crew_ask_task_question(p_task uuid, p_text text) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.crew_require_verified(); t public.club_tasks; q text := btrim(coalesce(p_text, ''));
begin
  select * into t from public.club_tasks where id = p_task and assignee_id = uid;
  if not found then raise exception 'Task not found' using errcode = 'P0001'; end if;
  if q = '' then raise exception 'Write your question first.' using errcode = 'P0001'; end if;
  if char_length(q) > 1000 then raise exception 'too_long' using errcode = 'P0001'; end if;
  if (select count(*) from public.club_task_questions where task_id = p_task and user_id = uid and created_at > now() - interval '1 day') >= 10 then
    raise exception 'rate_limited' using errcode = 'P0001';
  end if;
  insert into public.club_task_questions (task_id, user_id, body) values (p_task, uid, q);
  perform private.signal_club_admins(t.club_id, 'crew');
end $$;

-- ---------------------------------------------------------------------------
-- C6 / C7: side quests and clout
-- ---------------------------------------------------------------------------
create function private.quest_visible(q public.quests) returns boolean
language sql stable security definer set search_path = '' as $$
  select q.ends_at > now() and (q.scope = 'inter_college' or q.campus_id = private.my_campus())
$$;

create function private.quest_json(q public.quests) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', q.id, 'scope', q.scope, 'title', q.title, 'rule', q.rule, 'xp', q.xp, 'endsAtMs', private.crew_ms(q.ends_at),
    'enrolled', exists (select 1 from public.quest_entries e join public.club_members m on m.club_id = e.club_id
                        where e.quest_id = q.id and m.user_id = (select auth.uid()) and m.state = 'joined'),
    'seed', case when q.seed then true end))
$$;

create function public.crew_list_quests() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user(); a record; active jsonb;
begin
  select q as quest, e.progress, c.name as club_name into a
  from public.quest_entries e
  join public.quests q on q.id = e.quest_id
  join public.clubs c on c.id = e.club_id
  join public.club_members m on m.club_id = e.club_id and m.user_id = uid and m.state = 'joined'
  where q.target is not null and q.ends_at > now() and e.approved_at is null
  order by q.ends_at, e.created_at limit 1;
  if found then
    active := private.quest_json(a.quest) || jsonb_build_object(
      'daysLeft', ceil(extract(epoch from ((a.quest).ends_at - now())) / 86400)::integer,
      'progress', a.progress, 'target', (a.quest).target, 'squadLabel', 'Squad: ' || a.club_name, 'proof', (a.quest).rule);
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'active', active,
    'note', 'Quests score clubs, never individual people.')) || jsonb_build_object('open', coalesce((
      select jsonb_agg(private.quest_json(q) order by q.ends_at, q.title)
      from public.quests q
      where private.quest_visible(q) and q.id::text is distinct from (active ->> 'id')), '[]'::jsonb));
end $$;

-- Toggles the enrolment of the caller's club. A club the caller runs comes first, otherwise their earliest club.
create function public.crew_enroll_quest(p_quest uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.crew_require_verified(); q public.quests; e public.quest_entries; v_club uuid;
begin
  select * into q from public.quests x where x.id = p_quest and private.quest_visible(x);
  if not found then raise exception 'Quest not found' using errcode = 'P0001'; end if;
  select x.* into e from public.quest_entries x join public.club_members m on m.club_id = x.club_id and m.user_id = uid and m.state = 'joined'
   where x.quest_id = p_quest limit 1;
  if found then
    if e.enrolled_by is distinct from uid and private.club_admin_role(e.club_id) is null then raise exception 'forbidden' using errcode = '42501'; end if;
    if e.submitted_at is not null then raise exception 'already_submitted' using errcode = 'P0001'; end if;
    delete from public.quest_entries where quest_id = p_quest and club_id = e.club_id;
    perform private.crew_signal(uid, 'crew');
    return false;
  end if;
  select m.club_id into v_club from public.club_members m join public.clubs c on c.id = m.club_id
   where m.user_id = uid and m.state = 'joined' and c.campus_id = private.my_campus()
   order by (m.role = 'member'), m.joined_at, c.name limit 1;
  if v_club is null then raise exception 'club_required' using errcode = 'P0001'; end if;
  insert into public.quest_entries (quest_id, club_id, enrolled_by) values (p_quest, v_club, uid) on conflict do nothing;
  perform private.crew_signal(uid, 'crew');
  return true;
end $$;

create function public.crew_submit_quest(p_quest uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.crew_require_verified(); n integer;
begin
  update public.quest_entries e set submitted_at = coalesce(e.submitted_at, clock_timestamp())
  from public.quests q, public.club_members m
  where e.quest_id = p_quest and q.id = e.quest_id and q.ends_at > now() and q.target is not null and e.progress >= q.target
    and m.club_id = e.club_id and m.user_id = uid and m.state = 'joined';
  get diagnostics n = row_count;
  return n > 0;
end $$;

-- Server only: progress comes from check-ins and uploads, never from the app.
create function public.crew_set_quest_progress(p_quest uuid, p_club uuid, p_progress integer) returns void
language sql security definer set search_path = '' as $$
  update public.quest_entries set progress = greatest(p_progress, 0) where quest_id = p_quest and club_id = p_club
$$;

-- Ops: approve or send back a submitted quest. Approval gives the CLUB the XP, once.
create function public.crew_decide_quest(p_quest uuid, p_club uuid, p_approve boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare q public.quests;
begin
  if not private.is_ops() then raise exception 'forbidden' using errcode = '42501'; end if;
  update public.quest_entries set
    approved_at = case when p_approve then now() end,
    submitted_at = case when p_approve then submitted_at end
  where quest_id = p_quest and club_id = p_club and submitted_at is not null and approved_at is null;
  if not found then raise exception 'not_pending' using errcode = 'P0001'; end if;
  if p_approve then
    select * into q from public.quests where id = p_quest;
    insert into public.club_xp (club_id, source_kind, source_id, xp) values (p_club, 'quest', p_quest, q.xp) on conflict do nothing;
  end if;
  perform private.audit(case when p_approve then 'quest.approve' else 'quest.reject' end, 'quest', p_quest::text, jsonb_build_object('club', p_club));
end $$;

-- Ranks CLUBS only, by XP earned this month (India time). Highest first, name breaks ties.
create function public.crew_clout_board(p_scope text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user(); today timestamp := now() at time zone 'Asia/Kolkata'; since timestamptz; v_rows jsonb;
begin
  if p_scope not in ('campus', 'inter_college') then raise exception 'invalid_scope' using errcode = 'P0001'; end if;
  since := date_trunc('month', today) at time zone 'Asia/Kolkata';
  with scores as (
    select c.id, c.short, c.name, c.tint, c.seed,
           coalesce((select sum(x.xp) from public.club_xp x where x.club_id = c.id and x.at >= since), 0)::integer as xp,
           exists (select 1 from public.club_members m where m.club_id = c.id and m.user_id = uid and m.state = 'joined') as mine
    from public.clubs c
    where p_scope = 'inter_college' or c.campus_id = private.my_campus()
  ), ranked as (
    select s.*, row_number() over (order by s.xp desc, s.name) as rank from scores s
    where p_scope = 'campus' or s.xp > 0 or s.mine
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('rank', r.rank, 'clubId', r.id, 'short', r.short, 'name', r.name, 'tint', r.tint,
           'xp', r.xp, 'mine', r.mine, 'seed', case when r.seed then true end)) order by r.rank), '[]'::jsonb)
    into v_rows
  from (select * from ranked order by rank limit 100) r;
  return jsonb_build_object(
    'periodLabel', to_char(today, 'Mon') || ' · week ' || ceil(extract(day from today) / 7.0)::integer,
    'scope', p_scope, 'rows', v_rows,
    'scoringNote', 'Clubs earn XP from approved club tasks and completed Side Quests. Only clubs are ranked.')
    || case when jsonb_array_length(v_rows) > 0 and not exists (select 1 from jsonb_array_elements(v_rows) e where not (e ? 'seed'))
            then '{"seed": true}'::jsonb else '{}'::jsonb end;
end $$;

-- ---------------------------------------------------------------------------
-- C8: club chat
-- ---------------------------------------------------------------------------
create function private.channel_json(h public.club_channels) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('id', h.slug, 'clubId', h.club_id, 'name', h.slug, 'adminOnly', h.admin_only)
$$;

create function private.channels_json(p_club uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(private.channel_json(h) order by (h.slug <> 'general'), h.created_at), '[]'::jsonb)
  from public.club_channels h where h.club_id = p_club
$$;

create function private.require_channel(p_club uuid, p_channel text) returns public.club_channels
language plpgsql stable security definer set search_path = '' as $$
declare h public.club_channels;
begin
  perform private.require_club(p_club);
  select * into h from public.club_channels where club_id = p_club and slug = p_channel;
  if not found then raise exception 'Channel not found' using errcode = 'P0001'; end if;
  return h;
end $$;

create function private.channel_message_json(m public.club_messages, h public.club_channels) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', m.id, 'clubId', h.club_id, 'channelId', h.slug, 'text', m.body, 'atMs', private.crew_ms(m.created_at),
    'mine', m.sender_id = (select auth.uid()),
    'author', jsonb_strip_nulls(jsonb_build_object('id', m.sender_id, 'name', private.crew_person_name(m.sender_id),
      'initials', private.crew_initials(private.crew_person_name(m.sender_id)),
      'role', (select x.role from public.club_members x where x.club_id = h.club_id and x.user_id = m.sender_id and x.state = 'joined'))))
$$;

create function public.crew_list_channels(p_club uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c public.clubs := private.require_club(p_club);
begin
  return private.channels_json(c.id);
end $$;

-- Returns the channel screen and marks it read. Non-members get the channel list but no messages and no pin.
create function public.crew_get_channel(p_club uuid, p_channel text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); h public.club_channels := private.require_channel(p_club, p_channel);
  c public.clubs; mem public.club_members; can_read boolean; msgs jsonb := '[]'::jsonb; prev timestamptz;
begin
  select * into c from public.clubs where id = p_club;
  select * into mem from public.club_members where club_id = p_club and user_id = uid and state = 'joined';
  can_read := private.can_read_club_chat(p_club);
  if can_read then
    select coalesce(jsonb_agg(private.channel_message_json(m, h) order by m.created_at), '[]'::jsonb) into msgs
    from (select * from public.club_messages x where x.channel_id = h.id and not private.blocked_between(uid, x.sender_id)
          order by x.created_at desc limit 200) m;
    if mem.user_id is not null then
      select last_read_at into prev from public.club_channel_reads where channel_id = h.id and user_id = uid;
      insert into public.club_channel_reads (channel_id, user_id, last_read_at) values (h.id, uid, clock_timestamp())
      on conflict (channel_id, user_id) do update set last_read_at = excluded.last_read_at;
      if h.last_message_at is not null and (prev is null or prev < h.last_message_at) then
        perform private.crew_signal(uid, 'dm');
      end if;
    end if;
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
      'pinned', case when can_read and h.pinned_text is not null then jsonb_build_object('text', h.pinned_text, 'by', h.pinned_by) end))
    || jsonb_build_object(
      'club', private.club_summary(c),
      'channels', private.channels_json(p_club),
      'channel', private.channel_json(h),
      'messages', msgs,
      'memberCount', (select count(*) from public.club_members x where x.club_id = p_club and x.state = 'joined'),
      'onlineCount', 0,
      'muted', coalesce(mem.chat_muted, false),
      'canPost', mem.user_id is not null and (not h.admin_only or mem.role in ('lead', 'coordinator')));
end $$;

create function public.crew_send_channel_message(p_club uuid, p_channel text, p_text text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); h public.club_channels := private.require_channel(p_club, p_channel);
  v_role text; body_ text := btrim(coalesce(p_text, '')); m public.club_messages;
begin
  if not private.is_verified() then return jsonb_build_object('ok', false, 'reason', 'unverified'); end if;
  if private.restriction(uid) <> 'none' then return jsonb_build_object('ok', false, 'reason', 'restricted'); end if;
  select x.role into v_role from public.club_members x where x.club_id = p_club and x.user_id = uid and x.state = 'joined';
  if v_role is null then return jsonb_build_object('ok', false, 'reason', 'not_member'); end if;
  if h.admin_only and v_role = 'member' then return jsonb_build_object('ok', false, 'reason', 'admin_only'); end if;
  if body_ = '' then return jsonb_build_object('ok', false, 'reason', 'empty'); end if;
  if char_length(body_) > 2000 then raise exception 'too_long' using errcode = 'P0001'; end if;
  insert into public.club_messages (channel_id, sender_id, body) values (h.id, uid, body_) returning * into m;
  update public.club_channels set last_message_at = m.created_at where id = h.id;
  insert into public.club_channel_reads (channel_id, user_id, last_read_at, posted) values (h.id, uid, m.created_at, true)
  on conflict (channel_id, user_id) do update set last_read_at = excluded.last_read_at, posted = true;
  return jsonb_build_object('ok', true, 'message', private.channel_message_json(m, h));
end $$;

create function public.crew_set_channel_muted(p_club uuid, p_muted boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  update public.club_members set chat_muted = p_muted where club_id = p_club and user_id = uid and state = 'joined';
end $$;

-- ---------------------------------------------------------------------------
-- Crew HQ: club admins only. Only a lead changes roles.
-- ---------------------------------------------------------------------------
create function public.crew_admin_list_members(p_club uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_club_admin(p_club);
  return private.members_json(p_club, false);
end $$;

-- True when removing or demoting this person would leave the club with no lead at all.
create function private.is_last_lead(p_club uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.club_members where club_id = p_club and user_id = p_user and state = 'joined' and role = 'lead')
     and not exists (select 1 from public.club_members where club_id = p_club and user_id <> p_user and state = 'joined' and role = 'lead')
     and not exists (select 1 from public.staff_members where club_id = p_club and active and role = 'club_lead')
$$;

create function public.crew_admin_set_member_role(p_club uuid, p_user uuid, p_role text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if private.require_club_admin(p_club) <> 'lead' then raise exception 'forbidden' using errcode = '42501'; end if;
  if p_role not in ('lead', 'coordinator', 'member') then raise exception 'invalid_role' using errcode = 'P0001'; end if;
  perform 1 from public.clubs where id = p_club for update;
  if p_role <> 'lead' and private.is_last_lead(p_club, p_user) then raise exception 'last_lead' using errcode = 'P0001'; end if;
  update public.club_members set role = p_role where club_id = p_club and user_id = p_user and state = 'joined';
  if not found then raise exception 'Member not found' using errcode = 'P0001'; end if;
  perform private.audit('club.role', 'club', p_club::text, jsonb_build_object('user', p_user, 'role', p_role));
  perform private.crew_signal(p_user, 'crew');
end $$;

create function public.crew_admin_remove_member(p_club uuid, p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare my_role text := private.require_club_admin(p_club); target text;
begin
  perform 1 from public.clubs where id = p_club for update;
  select role into target from public.club_members where club_id = p_club and user_id = p_user and state = 'joined';
  if target is null then return; end if;
  if target <> 'member' and my_role <> 'lead' then raise exception 'forbidden' using errcode = '42501'; end if;
  if private.is_last_lead(p_club, p_user) then raise exception 'last_lead' using errcode = 'P0001'; end if;
  delete from public.club_members where club_id = p_club and user_id = p_user;
  delete from public.club_channel_reads r using public.club_channels h where h.id = r.channel_id and h.club_id = p_club and r.user_id = p_user;
  perform private.audit('club.remove_member', 'club', p_club::text, jsonb_build_object('user', p_user));
  perform private.crew_signal(p_user, 'crew');
  perform private.crew_signal(p_user, 'dm');
end $$;

create function public.crew_admin_list_approvals(p_club uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_club_admin(p_club);
  return coalesce((
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('clubId', m.club_id, 'userId', m.user_id, 'name', private.crew_person_name(m.user_id),
      'initials', private.crew_initials(private.crew_person_name(m.user_id)), 'requestedAtMs', private.crew_ms(m.joined_at),
      'seed', case when c.seed then true end)) order by m.joined_at)
    from public.club_members m join public.clubs c on c.id = m.club_id where m.club_id = p_club and m.state = 'pending'), '[]'::jsonb);
end $$;

create function public.crew_admin_decide_approval(p_club uuid, p_user uuid, p_approve boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_club_admin(p_club);
  if p_approve then
    update public.club_members set state = 'joined', role = 'member', joined_at = clock_timestamp()
    where club_id = p_club and user_id = p_user and state = 'pending';
  else
    delete from public.club_members where club_id = p_club and user_id = p_user and state = 'pending';
  end if;
  if found then
    perform private.audit(case when p_approve then 'club.join_approve' else 'club.join_reject' end, 'club', p_club::text, jsonb_build_object('user', p_user));
    perform private.crew_signal(p_user, 'crew');
  end if;
end $$;

create function public.crew_admin_list_tasks(p_club uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_club_admin(p_club);
  return coalesce((select jsonb_agg(private.task_json(t) order by t.due_at, t.created_at) from public.club_tasks t where t.club_id = p_club), '[]'::jsonb);
end $$;

-- p_reward: 'xp' (with p_xp) | 'certificate' | 'paid' (with p_pay_paise). The fee, GST and take-home are computed here.
create function public.crew_admin_create_task(
  p_club uuid, p_title text, p_assignee uuid, p_due timestamptz, p_deliverables text[], p_reward text,
  p_xp integer default null, p_pay_paise bigint default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); my_role text := private.require_club_admin(p_club); t public.club_tasks;
  v_rate integer; v_waived bigint; v_fee bigint; v_gst bigint; v_take bigint;
  title_ text := btrim(coalesce(p_title, '')); name_ text; items text[];
begin
  if title_ = '' or char_length(title_) > 140 then raise exception 'invalid_title' using errcode = 'P0001'; end if;
  if p_due is null or p_due < now() - interval '1 day' or p_due > now() + interval '1 year' then raise exception 'invalid_due' using errcode = 'P0001'; end if;
  select coalesce(array_agg(btrim(d) order by o), '{}') into items from unnest(coalesce(p_deliverables, '{}')) with ordinality u(d, o) where btrim(coalesce(d, '')) <> '';
  if cardinality(items) > 10 or exists (select 1 from unnest(items) d where char_length(d) > 200) then raise exception 'invalid_deliverables' using errcode = 'P0001'; end if;
  if p_reward is null or p_reward not in ('xp', 'certificate', 'paid') then raise exception 'invalid_reward' using errcode = 'P0001'; end if;
  if p_reward = 'xp' and (p_xp is null or p_xp not between 1 and 500) then raise exception 'invalid_reward' using errcode = 'P0001'; end if;
  if p_reward = 'paid' then
    if p_pay_paise is null or p_pay_paise not between 100 and 100000000 then raise exception 'invalid_amount' using errcode = 'P0001'; end if;
    -- Paid work is part of The Hustle, which a campus only gets at wave 3.
    if (select ca.wave from public.clubs c join public.campuses ca on ca.id = c.campus_id where c.id = p_club) < 3 then
      raise exception 'wave_locked' using errcode = 'P0001';
    end if;
  end if;
  if not exists (select 1 from public.club_members where club_id = p_club and user_id = p_assignee and state = 'joined') then
    raise exception 'Member not found' using errcode = 'P0001';
  end if;
  if p_reward = 'paid' then
    select th.fee_rate_bp, th.waived_paise, th.fee_paise, th.gst_paise, th.take_home_paise into v_rate, v_waived, v_fee, v_gst, v_take
    from private.take_home(p_pay_paise, 'club', private.lifetime_earned(p_assignee)) th;
  end if;
  name_ := private.crew_person_name(uid);
  insert into public.club_tasks (club_id, assignee_id, created_by, from_name, reviewer_name, title, deliverables, due_at, reward_kind, xp,
                                 pay_paise, fee_rate_bp, waived_paise, fee_paise, gst_paise, take_home_paise, gig_id)
  values (p_club, p_assignee, uid, name_, name_ || ' · ' || my_role, title_, items, p_due, p_reward,
          case when p_reward = 'xp' then p_xp end,
          case when p_reward = 'paid' then p_pay_paise end,
          case when p_reward = 'paid' then v_rate end,
          case when p_reward = 'paid' then v_waived end,
          case when p_reward = 'paid' then v_fee end,
          case when p_reward = 'paid' then v_gst end,
          case when p_reward = 'paid' then v_take end,
          case when p_reward = 'paid' then gen_random_uuid() end)
  returning * into t;
  perform private.audit('club.task_create', 'club_task', t.id::text, jsonb_build_object('club', p_club, 'assignee', p_assignee));
  perform private.crew_signal(p_assignee, 'crew');
  return private.task_json(t);
end $$;

create function public.crew_admin_review_task(p_task uuid, p_decision text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); t public.club_tasks; nxt text; note_ text := btrim(coalesce(p_note, ''));
begin
  if uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into t from public.club_tasks where id = p_task for update;
  if not found or private.club_admin_role(t.club_id) is null then raise exception 'Task not found' using errcode = 'P0001'; end if;
  perform private.require_club_admin(t.club_id);
  nxt := case when p_decision in ('approve', 'request_revision') then private.next_task_status(t.status, p_decision) end;
  if nxt is null then raise exception 'This task is not in review.' using errcode = 'P0001'; end if;
  -- Nobody signs off their own work.
  if p_decision = 'approve' and t.assignee_id = uid then raise exception 'own_task' using errcode = 'P0001'; end if;
  if char_length(note_) > 1000 then raise exception 'too_long' using errcode = 'P0001'; end if;
  update public.club_tasks set
    status = nxt,
    approved_at = case when nxt = 'approved' then clock_timestamp() end,
    revision_by = case when nxt = 'revision' and note_ <> '' then private.crew_person_name(uid) end,
    revision_text = case when nxt = 'revision' and note_ <> '' then note_ end
  where id = p_task returning * into t;
  if nxt = 'approved' and t.reward_kind = 'xp' then
    insert into public.club_xp (club_id, source_kind, source_id, xp) values (t.club_id, 'task', t.id, t.xp) on conflict do nothing;
  end if;
  perform private.audit('club.task_' || p_decision, 'club_task', t.id::text, jsonb_build_object('club', t.club_id));
  perform private.crew_signal(t.assignee_id, 'crew');
  return private.task_json(t);
end $$;

create function public.crew_admin_create_channel(p_club uuid, p_name text, p_admin_only boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare s text; h public.club_channels;
begin
  perform private.require_club_admin(p_club);
  s := btrim(regexp_replace(lower(btrim(coalesce(p_name, ''))), '[^a-z0-9]+', '-', 'g'), '-');
  s := btrim(left(s, 40), '-');
  if s = '' then raise exception 'Name the channel' using errcode = 'P0001'; end if;
  if (select count(*) from public.club_channels where club_id = p_club) >= 20 then raise exception 'channel_limit' using errcode = 'P0001'; end if;
  insert into public.club_channels (club_id, slug, admin_only) values (p_club, s, coalesce(p_admin_only, false))
  on conflict (club_id, slug) do nothing returning * into h;
  if h.id is null then raise exception 'That channel exists' using errcode = 'P0001'; end if;
  return private.channel_json(h);
end $$;

create function public.crew_admin_pin_message(p_club uuid, p_channel text, p_text text) returns void
language plpgsql security definer set search_path = '' as $$
declare h public.club_channels; body_ text := btrim(coalesce(p_text, ''));
begin
  perform private.require_club_admin(p_club);
  h := private.require_channel(p_club, p_channel);
  if char_length(body_) > 500 then raise exception 'too_long' using errcode = 'P0001'; end if;
  update public.club_channels set
    pinned_text = nullif(body_, ''),
    pinned_by = case when body_ <> '' then 'ADMIN · ' || upper(private.crew_person_name((select auth.uid()))) end
  where id = h.id;
end $$;

-- Posts as the club, always with the admin's real name. There is no anonymous option.
create function public.crew_admin_post(p_club uuid, p_body text, p_event text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); my_role text; body_ text := btrim(coalesce(p_body, '')); p public.club_posts; ev text; ev_json jsonb;
begin
  if uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  my_role := private.club_admin_role(p_club);
  if my_role is null then return jsonb_build_object('ok', false, 'reason', 'not_admin'); end if;
  if private.restriction(uid) <> 'none' then raise exception 'restricted' using errcode = 'P0001'; end if;
  if body_ = '' then return jsonb_build_object('ok', false, 'reason', 'empty'); end if;
  if char_length(body_) > 4000 then raise exception 'too_long' using errcode = 'P0001'; end if;
  select e.id, jsonb_build_object('id', e.id, 'title', e.title, 'dateMs', private.crew_ms(e.starts_at)) into ev, ev_json
  from private.club_events(p_club) e where e.id = p_event limit 1;
  insert into public.club_posts (club_id, body, event_id, posted_by, posted_by_name, posted_by_role)
  values (p_club, body_, ev, uid, private.crew_person_name(uid), my_role) returning * into p;
  return jsonb_build_object('ok', true, 'post', jsonb_strip_nulls(jsonb_build_object(
    'id', p.id, 'clubId', p.club_id, 'body', p.body, 'atMs', private.crew_ms(p.created_at), 'event', ev_json,
    'postedBy', jsonb_build_object('id', uid, 'name', p.posted_by_name, 'role', p.posted_by_role))));
end $$;

-- ---------------------------------------------------------------------------
-- Realtime and grants
-- ---------------------------------------------------------------------------
do $pub$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.live_signals, public.club_channels;
  end if;
end $pub$;

grant execute on function private.can_read_club_chat(uuid), private.club_admin_role(uuid) to authenticated;
grant execute on function
  public.crew_list_clubs(text), public.crew_get_club(uuid), public.crew_join_club(uuid), public.crew_list_posts(uuid), public.crew_list_events(uuid),
  public.crew_list_members(uuid), public.crew_list_tasks(text), public.crew_get_task(uuid), public.crew_advance_task(uuid, text, text),
  public.crew_ask_task_question(uuid, text), public.crew_list_quests(), public.crew_enroll_quest(uuid), public.crew_submit_quest(uuid),
  public.crew_decide_quest(uuid, uuid, boolean), public.crew_clout_board(text), public.crew_list_channels(uuid), public.crew_get_channel(uuid, text),
  public.crew_send_channel_message(uuid, text, text), public.crew_set_channel_muted(uuid, boolean), public.crew_admin_list_members(uuid),
  public.crew_admin_set_member_role(uuid, uuid, text), public.crew_admin_remove_member(uuid, uuid), public.crew_admin_list_approvals(uuid),
  public.crew_admin_decide_approval(uuid, uuid, boolean), public.crew_admin_list_tasks(uuid),
  public.crew_admin_create_task(uuid, text, uuid, timestamptz, text[], text, integer, bigint),
  public.crew_admin_review_task(uuid, text, text), public.crew_admin_create_channel(uuid, text, boolean),
  public.crew_admin_pin_message(uuid, text, text), public.crew_admin_post(uuid, text, text)
to authenticated;
-- Server only.
grant execute on function public.crew_set_quest_progress(uuid, uuid, integer) to service_role;
