-- You: own profile content, other students' profiles (P2), notices (X1), search (X2) and settings (P3).
-- Everything is read through functions that reuse the visibility rules of each domain, so blocks, anonymity
-- and moderation behave the same here as on the original screens.

create table public.user_settings (
  user_id uuid primary key references public.users (id) on delete cascade,
  replies boolean not null default true,
  dms boolean not null default true,
  notices boolean not null default true,
  events boolean not null default true,
  quiet_hours boolean not null default true,
  quiet_start text not null default '22:00' check (quiet_start ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  quiet_end text not null default '08:00' check (quiet_end ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  -- When a requested account deletion becomes final. A scheduled job that deletes the account is still to be built.
  deletion_at timestamptz
);
alter table public.user_settings enable row level security;
create policy user_settings_read_own on public.user_settings for select to authenticated using (user_id = (select auth.uid()));
grant select on public.user_settings to authenticated;

create table public.notice_reads (
  user_id uuid not null references public.users (id) on delete cascade,
  notice_id uuid not null, -- an official_notices or club_posts id
  read_at timestamptz not null default now(),
  primary key (user_id, notice_id)
);
alter table public.notice_reads enable row level security;
create policy notice_reads_read_own on public.notice_reads for select to authenticated using (user_id = (select auth.uid()));
grant select on public.notice_reads to authenticated;

-- ---------------------------------------------------------------------------
-- Notices
-- ---------------------------------------------------------------------------
-- College notices for the caller's campus (non-urgent ones only while they follow them) and posts from the clubs
-- they have joined.
create function private.you_notice_rows(p_user uuid)
returns table (id uuid, kind text, short text, from_name text, badge text, at timestamptz, urgent boolean, title text, body text, seed boolean, read boolean)
language sql stable security definer set search_path = '' as $$
  select n.id, n.kind, n.short, n.from_name, n.badge, n.at, n.urgent, n.title, n.body, n.seed,
         exists (select 1 from public.notice_reads r where r.user_id = p_user and r.notice_id = n.id)
  from (
    select o.id, 'College'::text as kind, c.short, o.from_name, 'OFFICIAL'::text as badge, o.created_at as at, o.urgent, o.title, o.body, o.seed
    from public.users u
    join public.campuses c on c.id = u.campus_id
    join public.official_notices o on o.campus_id = u.campus_id
    where u.id = p_user and (o.urgent or u.follow_notices) and (o.expires_at is null or o.expires_at > now())
    union all
    select p.id, 'Clubs', cl.short, cl.name, 'CLUB', p.created_at, false,
           case when char_length(split_part(p.body, E'\n', 1)) > 80 then left(split_part(p.body, E'\n', 1), 77) || '...' else split_part(p.body, E'\n', 1) end,
           p.body, p.seed
    from public.club_members m
    join public.clubs cl on cl.id = m.club_id
    join public.club_posts p on p.club_id = m.club_id
    where m.user_id = p_user and m.state = 'joined' and cl.campus_id = (select campus_id from public.users where users.id = p_user)
  ) n
$$;

create function public.you_notices() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return coalesce((
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
        'id', n.id, 'kind', n.kind, 'short', n.short, 'from', n.from_name, 'badge', n.badge, 'at', private.epoch_ms(n.at),
        'urgent', n.urgent, 'title', n.title, 'body', n.body, 'read', n.read, 'seed', nullif(n.seed, false)))
      order by n.read, n.urgent desc, n.at desc)
    from (select * from private.you_notice_rows(uid) order by at desc limit 100) n), '[]'::jsonb);
end $$;

create function public.you_unread_notices() returns integer
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return (select count(*) from private.you_notice_rows(uid) n where not n.read);
end $$;

-- p_id null marks everything the caller can currently see.
create function public.you_mark_notice_read(p_id uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  insert into public.notice_reads (user_id, notice_id)
    select uid, n.id from private.you_notice_rows(uid) n where p_id is null or n.id = p_id
    on conflict do nothing;
end $$;

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------
create function private.you_settings_json(p_user uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'notifications', jsonb_build_object(
      'replies', coalesce(s.replies, true), 'dms', coalesce(s.dms, true), 'notices', coalesce(s.notices, true),
      'events', coalesce(s.events, true), 'quietHours', coalesce(s.quiet_hours, true),
      'readReceipts', private.receipts_on(p_user)),
    'quietStart', coalesce(s.quiet_start, '22:00'), 'quietEnd', coalesce(s.quiet_end, '08:00'),
    'deletionAt', case when s.deletion_at is not null then private.epoch_ms(s.deletion_at) end)
  from (select 1) one left join public.user_settings s on s.user_id = p_user
$$;

create function public.you_settings() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return private.you_settings_json(uid);
end $$;

-- p_patch: { notifications?: { replies?, dms?, notices?, events?, quietHours?, readReceipts? }, quietStart?, quietEnd? }
create function public.you_update_settings(p_patch jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); n jsonb := coalesce(p_patch -> 'notifications', '{}'::jsonb);
begin
  insert into public.user_settings (user_id) values (uid) on conflict do nothing;
  update public.user_settings set
    replies = coalesce((n ->> 'replies')::boolean, replies),
    dms = coalesce((n ->> 'dms')::boolean, dms),
    notices = coalesce((n ->> 'notices')::boolean, notices),
    events = coalesce((n ->> 'events')::boolean, events),
    quiet_hours = coalesce((n ->> 'quietHours')::boolean, quiet_hours),
    quiet_start = coalesce(p_patch ->> 'quietStart', quiet_start),
    quiet_end = coalesce(p_patch ->> 'quietEnd', quiet_end)
  where user_id = uid;
  if n ? 'readReceipts' then perform public.dm_set_read_receipts((n ->> 'readReceipts')::boolean); end if;
  return private.you_settings_json(uid);
end $$;

-- Starts or cancels the 30-day deletion grace. Asking again does not move the date.
create function public.you_set_deletion(p_on boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  insert into public.user_settings (user_id) values (uid) on conflict do nothing;
  update public.user_settings set deletion_at = case when p_on then coalesce(deletion_at, now() + interval '30 days') end where user_id = uid;
  perform private.audit(case when p_on then 'account_deletion_requested' else 'account_deletion_cancelled' end, 'user', uid::text, '{}'::jsonb);
  return private.you_settings_json(uid);
end $$;

-- ---------------------------------------------------------------------------
-- Own content (P1) and other students (P2)
-- ---------------------------------------------------------------------------
create function public.you_content(p_tab text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  if p_tab = 'posts' then
    -- The caller's own posts, anonymous ones included: only they can call this for themselves.
    return coalesce((
      select jsonb_agg(jsonb_build_object(
          'id', p.id, 'tile', case when p.is_anon then 'ANON' else 'ME' end, 'tileKind', case when p.is_anon then 'anon' else 'named' end,
          'title', coalesce(nullif(p.body, ''), initcap(p.kind) || ' post'),
          'meta', concat_ws(' · ', case when p.is_anon then 'Anonymous — only you see this here' else 'Named' end, '▲ ' || p.score,
                            case when p.status = 'held' then 'With mods' when p.under_review then 'Under review' end),
          'href', '/post/' || p.id, 'seed', p.seed)
        order by p.created_at desc)
      from public.posts p where p.author_id = uid and p.in_feed and p.status <> 'removed'), '[]'::jsonb);
  elsif p_tab = 'notes' then
    return coalesce((
      select jsonb_agg(jsonb_build_object(
          'id', n.id, 'tile', upper(n.kind), 'tileKind', n.kind, 'title', n.title,
          'meta', concat_ws(' · ', '▲ ' || n.upvotes, n.saves || ' saves', case when n.is_anon then 'Anonymous' end),
          'href', '/note/' || n.id, 'seed', n.seed)
        order by n.created_at desc)
      from public.notes n where n.author_id = uid and n.status <> 'removed'), '[]'::jsonb);
  elsif p_tab = 'saved' then
    return coalesce((
      select jsonb_agg(x.item order by x.at desc) from (
        select s.created_at as at, jsonb_build_object(
            'id', n.id, 'tile', upper(n.kind), 'tileKind', n.kind, 'title', n.title, 'meta', 'Saved offline', 'href', '/note/' || n.id, 'seed', n.seed) as item
        from public.note_saves s join public.notes n on n.id = s.note_id
        where s.user_id = uid and n.status = 'live' and private.study_note_visible(n.id)
        union all
        select s.created_at, jsonb_build_object(
            'id', p.id, 'tile', 'TEA', 'tileKind', 'tea', 'title', coalesce(nullif(p.body, ''), initcap(p.kind) || ' post'),
            'meta', 'Post · ' || case when p.is_anon then 'Anonymous' else coalesce((select name from public.profiles where user_id = p.author_id), 'Student') end,
            'href', '/post/' || p.id, 'seed', p.seed)
        from public.saves s join public.posts p on p.id = s.post_id
        where s.user_id = uid and p.in_feed and private.post_visible(p, uid)
      ) x), '[]'::jsonb);
  end if;
  raise exception 'invalid' using errcode = 'P0001';
end $$;

-- Same campus only (or yourself). Blocked, removed and unfinished accounts read as "Not found".
-- Anonymous posts and notes never appear, so a profile cannot be used to unmask anyone.
create function public.you_profile(p_user uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user(); r record;
begin
  select pr.*, u.verified_status into r
  from public.profiles pr join public.users u on u.id = pr.user_id
  where pr.user_id = p_user
    and (p_user = uid or (u.campus_id = private.my_campus() and u.onboarding = 'done'
         and not private.blocked_between(uid, p_user) and private.restriction(p_user) <> 'removed'));
  if not found then
    -- Someone you blocked yourself stays reachable as an empty card, so you can unblock them.
    if exists (select 1 from public.blocks b where b.blocker_id = uid and b.blocked_id = p_user) then
      select pr.*, u.verified_status into r from public.profiles pr join public.users u on u.id = pr.user_id where pr.user_id = p_user;
      return jsonb_build_object('id', p_user, 'name', r.name, 'initials', private.initials(r.name), 'username', r.username, 'degree', r.degree,
        'dept', r.dept, 'year', r.year, 'bio', '', 'verified', r.verified_status = 'verified', 'clubs', '[]'::jsonb, 'posts', '[]'::jsonb,
        'notes', '[]'::jsonb, 'notesCount', 0, 'connected', false, 'blocked', true, 'isSelf', false);
    end if;
    raise exception 'Not found' using errcode = 'P0001';
  end if;
  return jsonb_build_object(
    'id', r.user_id, 'name', r.name, 'initials', private.initials(r.name), 'username', r.username, 'degree', r.degree, 'dept', r.dept,
    'year', r.year, 'bio', '', 'verified', r.verified_status = 'verified',
    'clubs', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', c.id, 'name', c.name, 'role', case when m.role <> 'member' then 'admin' end)) order by c.name)
                       from public.club_members m join public.clubs c on c.id = m.club_id where m.user_id = p_user and m.state = 'joined'), '[]'::jsonb),
    'posts', coalesce((select jsonb_agg(x.item order by x.at desc) from (
                         select p.created_at as at, jsonb_build_object('id', p.id, 'title', coalesce(nullif(p.body, ''), initcap(p.kind) || ' post'),
                                  'meta', '#' || p.topic || ' · ▲ ' || p.score) as item
                         from public.posts p
                         where p.author_id = p_user and not p.is_anon and p.in_feed and p.status = 'live' and not p.under_review and private.post_visible(p, uid)
                         order by p.created_at desc limit 20) x), '[]'::jsonb),
    'notes', coalesce((select jsonb_agg(x.item order by x.at desc) from (
                         select n.created_at as at, jsonb_build_object('id', n.id, 'title', n.title, 'meta', upper(n.kind) || ' · ▲ ' || n.upvotes) as item
                         from public.notes n
                         where n.author_id = p_user and not n.is_anon and n.status = 'live' and private.study_note_visible(n.id)
                         order by n.created_at desc limit 20) x), '[]'::jsonb),
    'notesCount', (select count(*) from public.notes n where n.author_id = p_user and not n.is_anon and n.status = 'live' and private.study_note_visible(n.id)),
    'connected', exists (select 1 from public.dm_chats d where d.user_low = least(uid, p_user) and d.user_high = greatest(uid, p_user) and private.dm_accepted(d)),
    'blocked', exists (select 1 from public.blocks b where b.blocker_id = uid and b.blocked_id = p_user),
    'isSelf', p_user = uid);
end $$;

-- ---------------------------------------------------------------------------
-- Search (own campus only)
-- ---------------------------------------------------------------------------
create function public.you_search(p_query text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  uid uuid := private.require_user();
  campus uuid := private.my_campus();
  q text := btrim(coalesce(p_query, ''));
  pat text;
  notes jsonb; posts jsonb; events jsonb; clubs jsonb;
begin
  if q = '' or campus is null then
    return jsonb_build_object('notes', '[]'::jsonb, 'posts', '[]'::jsonb, 'events', '[]'::jsonb, 'clubs', '[]'::jsonb);
  end if;
  pat := '%' || replace(replace(replace(left(q, 60), '\', '\\'), '%', '\%'), '_', '\_') || '%';

  select coalesce(jsonb_agg(x.item order by x.rank desc), '[]'::jsonb) into notes from (
    select 1000000 as rank, jsonb_build_object('id', s.id, 'kind', 'subject', 'tile', 'SUBJ', 'title', s.code || ' · ' || s.name,
             'meta', (select count(*) from public.notes n where n.subject_id = s.id and n.status = 'live' and private.study_note_visible(n.id)) || ' notes and PYQs',
             'href', '/subject/' || s.id, 'seed', s.seed) as item
    from public.subjects s where s.campus_id = campus and (s.name ilike pat or s.code ilike pat or s.short ilike pat)
    union all
    select n.upvotes, jsonb_build_object('id', n.id, 'kind', 'note', 'tile', upper(n.kind), 'title', n.title,
             'meta', '▲ ' || n.upvotes || ' · ' || n.saves || ' saves', 'href', '/note/' || n.id, 'seed', n.seed)
    from public.notes n where n.campus_id = campus and n.status = 'live' and n.title ilike pat and private.study_note_visible(n.id)
    limit 20) x;

  select coalesce(jsonb_agg(x.item order by x.at desc), '[]'::jsonb) into posts from (
    select p.created_at as at, jsonb_build_object('id', p.id, 'kind', 'post', 'tile', 'POST', 'title', p.body,
             'meta', case when p.is_anon then 'Anonymous' else coalesce((select name from public.profiles where user_id = p.author_id), 'Student') end || ' · #' || p.topic,
             'href', '/post/' || p.id, 'seed', p.seed) as item
    from public.posts p
    where p.campus_id = campus and p.in_feed and p.status = 'live' and not p.under_review and p.body ilike pat and private.post_visible(p, uid)
    order by p.created_at desc limit 20) x;

  select coalesce(jsonb_agg(x.item order by x.at), '[]'::jsonb) into events from (
    select e.starts_at as at, jsonb_build_object('id', e.id, 'kind', 'event', 'tile', upper(to_char(e.starts_at at time zone 'Asia/Kolkata', 'Mon DD')),
             'title', e.title, 'meta', e.host_name || ' · ' || e.venue, 'href', '/event/' || e.id, 'seed', e.seed) as item
    from public.events e
    where e.campus_id = campus and e.cancelled_at is null and (e.title ilike pat or e.host_name ilike pat or e.category ilike pat)
    order by e.starts_at desc limit 20) x;

  select coalesce(jsonb_agg(x.item order by x.name), '[]'::jsonb) into clubs from (
    select c.name, jsonb_build_object('id', c.id, 'kind', 'club', 'tile', c.short, 'title', c.name, 'meta', c.category, 'href', '/club/' || c.id, 'seed', c.seed) as item
    from public.clubs c where c.campus_id = campus and (c.name ilike pat or c.category ilike pat or c.short ilike pat)
    order by c.name limit 20) x;

  return jsonb_build_object('notes', notes, 'posts', posts, 'events', events, 'clubs', clubs);
end $$;

grant execute on function
  public.you_notices(), public.you_unread_notices(), public.you_mark_notice_read(uuid),
  public.you_settings(), public.you_update_settings(jsonb), public.you_set_deletion(boolean),
  public.you_content(text), public.you_profile(uuid), public.you_search(text)
to authenticated;
