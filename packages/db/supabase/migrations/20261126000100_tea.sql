-- Tea: posts, media, polls, comments, votes, saves, stories, communities, official notices, uploads,
-- strike notices and appeals. Clients have NO direct access to any table that carries an author: every read
-- and write goes through the functions below, so anonymous authorship never leaves the database.

-- Karma below zero is remembered here so that vote / unvote cycles can never mint karma.
alter table public.users add column karma_debt integer not null default 0 check (karma_debt >= 0);

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.communities (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9-]{2,40}$'),
  name text not null check (char_length(name) between 2 and 80),
  tags text[] not null check (cardinality(tags) between 1 and 12),
  tint text not null default '#D4FF3A' check (tint ~ '^#[0-9A-Fa-f]{6}$'),
  seed boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.communities enable row level security;
create policy communities_read on public.communities for select to authenticated using (true);
grant select on public.communities to authenticated;

create table public.community_members (
  community_id uuid not null references public.communities (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (community_id, user_id)
);
create index community_members_user_idx on public.community_members (user_id);
alter table public.community_members enable row level security;
create policy community_members_read_own on public.community_members for select to authenticated using (user_id = (select auth.uid()));
grant select on public.community_members to authenticated;

create table public.official_notices (
  id uuid primary key default gen_random_uuid(),
  campus_id uuid not null references public.campuses (id) on delete cascade,
  from_name text not null default 'College office',
  title text not null check (char_length(title) between 2 and 160),
  body text not null default '' check (char_length(body) <= 4000),
  urgent boolean not null default false,
  seed boolean not null default false,
  created_at timestamptz not null default now(),
  expires_at timestamptz
);
create index official_notices_campus_idx on public.official_notices (campus_id, created_at desc);
alter table public.official_notices enable row level security;
create policy official_notices_read_campus on public.official_notices for select to authenticated using (campus_id = private.my_campus());
grant select on public.official_notices to authenticated;

create table public.posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references public.users (id) on delete cascade,
  author_campus_id uuid not null references public.campuses (id),
  campus_id uuid references public.campuses (id),
  community_id uuid references public.communities (id) on delete cascade,
  college_name text,
  is_anon boolean not null default false,
  kind text not null check (kind in ('text', 'photo', 'carousel', 'poll', 'video')),
  topic text not null check (char_length(topic) between 1 and 40),
  body text not null default '' check (char_length(body) <= 1000),
  in_feed boolean not null default true,
  status text not null default 'live' check (status in ('live', 'held', 'removed')),
  under_review boolean not null default false,
  hold_rule text,
  score integer not null default 0,
  poll_ends_at timestamptz,
  event_id text,
  badge text,
  seed boolean not null default false,
  created_at timestamptz not null default clock_timestamp(),
  check (num_nonnulls(campus_id, community_id) = 1)
);
create index posts_campus_idx on public.posts (campus_id, created_at desc) where campus_id is not null;
create index posts_community_idx on public.posts (community_id, created_at desc) where community_id is not null;
create index posts_author_idx on public.posts (author_id);
alter table public.posts enable row level security; -- no policies, no grants: functions only

create table public.post_media (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts (id) on delete cascade,
  position smallint not null,
  path text,
  kind text not null check (kind in ('image', 'video')),
  ratio numeric not null check (ratio > 0 and ratio <= 20),
  alt text not null default '' check (char_length(alt) <= 300),
  tint text,
  filter text check (char_length(filter) <= 40),
  blurred boolean,
  duration_sec numeric,
  size_bytes bigint,
  seed boolean not null default false,
  unique (post_id, position)
);
create index post_media_path_idx on public.post_media (path);
alter table public.post_media enable row level security;

create table public.stories (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references public.users (id) on delete cascade, -- stories are never anonymous
  campus_id uuid not null references public.campuses (id),
  post_id uuid not null references public.posts (id) on delete cascade, -- the source post carries the safety status
  media_id uuid not null references public.post_media (id) on delete cascade,
  caption text,
  audience text not null default 'campus' check (audience in ('campus', 'close')),
  poll_question text,
  under_review boolean not null default false,
  removed boolean not null default false,
  seed boolean not null default false,
  created_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null default clock_timestamp() + interval '24 hours'
);
create index stories_campus_idx on public.stories (campus_id, expires_at);
alter table public.stories enable row level security;

create table public.story_seen (
  user_id uuid not null references public.users (id) on delete cascade,
  author_id uuid not null references public.users (id) on delete cascade,
  seen_at timestamptz not null default clock_timestamp(),
  primary key (user_id, author_id)
);
alter table public.story_seen enable row level security;

-- Kept until the DM domain delivers story replies into chats.
create table public.story_replies (
  id uuid primary key default gen_random_uuid(),
  story_id uuid not null references public.stories (id) on delete cascade,
  sender_id uuid not null references public.users (id) on delete cascade,
  body text not null check (char_length(body) between 1 and 500),
  created_at timestamptz not null default now()
);
alter table public.story_replies enable row level security;

-- Who may see 'close' stories. Nothing writes this yet, so close stories are visible to their author only.
create table public.close_connections (
  owner_id uuid not null references public.users (id) on delete cascade,
  friend_id uuid not null references public.users (id) on delete cascade,
  primary key (owner_id, friend_id)
);
alter table public.close_connections enable row level security;

create table public.poll_options (
  id uuid primary key default gen_random_uuid(),
  post_id uuid references public.posts (id) on delete cascade,
  story_id uuid references public.stories (id) on delete cascade,
  position smallint not null,
  label text not null check (char_length(label) between 1 and 80),
  check (num_nonnulls(post_id, story_id) = 1)
);
create index poll_options_post_idx on public.poll_options (post_id);
create index poll_options_story_idx on public.poll_options (story_id);
alter table public.poll_options enable row level security;

create table public.poll_votes (
  user_id uuid not null references public.users (id) on delete cascade,
  option_id uuid not null references public.poll_options (id) on delete cascade,
  post_id uuid references public.posts (id) on delete cascade,
  story_id uuid references public.stories (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, option_id),
  unique (user_id, post_id),
  unique (user_id, story_id)
);
create index poll_votes_option_idx on public.poll_votes (option_id);
alter table public.poll_votes enable row level security;

create table public.comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts (id) on delete cascade,
  parent_id uuid references public.comments (id) on delete cascade,
  author_id uuid not null references public.users (id) on delete cascade,
  is_anon boolean not null default false,
  body text not null check (char_length(body) between 1 and 1000),
  status text not null default 'live' check (status in ('live', 'removed')),
  under_review boolean not null default false,
  score integer not null default 0,
  seed boolean not null default false,
  created_at timestamptz not null default clock_timestamp()
);
create index comments_post_idx on public.comments (post_id, created_at);
alter table public.comments enable row level security;

create table public.post_votes (
  post_id uuid not null references public.posts (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  value smallint not null check (value in (-1, 1)),
  primary key (post_id, user_id)
);
alter table public.post_votes enable row level security;

create table public.comment_votes (
  comment_id uuid not null references public.comments (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  value smallint not null check (value in (-1, 1)),
  primary key (comment_id, user_id)
);
alter table public.comment_votes enable row level security;

create table public.saves (
  user_id uuid not null references public.users (id) on delete cascade,
  post_id uuid not null references public.posts (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, post_id)
);
alter table public.saves enable row level security;

-- Upload slots. Object names are random and never contain the uploader's id, because a media URL of an
-- anonymous post is handed to every viewer.
create table public.tea_uploads (
  path text primary key,
  user_id uuid not null references public.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  used_at timestamptz
);
create index tea_uploads_user_idx on public.tea_uploads (user_id) where used_at is null;
alter table public.tea_uploads enable row level security;

-- Blocking the author of something anonymous. Kept apart from public.blocks (which the blocker can read, and
-- which would name the author). It only hides the reported item from the blocker; anything wider would let the
-- blocker work out who wrote it.
create table public.anon_blocks (
  id uuid primary key default gen_random_uuid(),
  blocker_id uuid not null references public.users (id) on delete cascade,
  blocked_id uuid not null references public.users (id) on delete cascade,
  target_kind text not null,
  target_id text not null,
  created_at timestamptz not null default now(),
  unique (blocker_id, target_kind, target_id)
);
alter table public.anon_blocks enable row level security;

create table public.appeals (
  id uuid primary key default gen_random_uuid(),
  strike_id uuid not null unique references public.strikes (id) on delete cascade, -- one appeal per removal
  user_id uuid not null references public.users (id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'restored', 'upheld')),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  decided_by uuid references auth.users (id) on delete set null
);
alter table public.appeals enable row level security;
create policy appeals_read_own on public.appeals for select to authenticated using (user_id = (select auth.uid()));
grant select (id, strike_id, user_id, status, created_at, decided_at) on public.appeals to authenticated;

create table public.notice_dismissals (
  user_id uuid not null references public.users (id) on delete cascade,
  notice_id uuid not null,
  primary key (user_id, notice_id)
);
alter table public.notice_dismissals enable row level security;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
create function private.epoch_ms(p timestamptz) returns bigint
language sql immutable set search_path = '' as $$ select floor(extract(epoch from p) * 1000)::bigint $$;

create function private.initials(p_name text) returns text
language sql immutable set search_path = '' as $$
  select coalesce(upper(left(string_agg(left(w, 1), '' order by i), 2)), '')
  from unnest(regexp_split_to_array(btrim(coalesce(p_name, '')), '\s+')) with ordinality as x(w, i)
$$;

create function private.add_karma(p_user uuid, p_delta integer) returns void
language sql security definer set search_path = '' as $$
  update public.users set
    karma = greatest(0, karma - karma_debt + p_delta),
    karma_debt = greatest(0, -(karma - karma_debt + p_delta))
  where id = p_user and p_delta <> 0
$$;

-- Score and karma follow the vote rows, including rows removed with a deleted account.
create function private.on_vote() returns trigger
language plpgsql security definer set search_path = '' as $$
declare d integer; voter uuid; target uuid; author uuid;
begin
  d := case when tg_op = 'DELETE' then -old.value when tg_op = 'INSERT' then new.value else new.value - old.value end;
  voter := case when tg_op = 'DELETE' then old.user_id else new.user_id end;
  if tg_table_name = 'post_votes' then
    target := case when tg_op = 'DELETE' then old.post_id else new.post_id end;
    update public.posts set score = score + d where id = target returning author_id into author;
  else
    target := case when tg_op = 'DELETE' then old.comment_id else new.comment_id end;
    update public.comments set score = score + d where id = target returning author_id into author;
  end if;
  if author is not null and author <> voter then perform private.add_karma(author, d); end if;
  return null;
end $$;
create trigger post_votes_score after insert or update or delete on public.post_votes for each row execute function private.on_vote();
create trigger comment_votes_score after insert or update or delete on public.comment_votes for each row execute function private.on_vote();

-- End of the running mute (2 strikes, 24 h) or ban (3 strikes, 7 days), else null.
create function private.restricted_until(p_user uuid) returns timestamptz
language sql stable security definer set search_path = '' as $$
  with a as (select count(*) as n, max(created_at) as last from public.strikes where user_id = p_user and revoked_at is null and expires_at > now())
  select case
    when n = 2 and last + interval '24 hours' > now() then last + interval '24 hours'
    when n = 3 and last + interval '7 days' > now() then last + interval '7 days'
  end
  from a
$$;

-- 20 karma, a 7-day-old account and no active strike.
create function private.anon_unlocked(p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select karma >= 20 and created_at <= now() - interval '7 days' from public.users where id = p_user), false)
     and private.active_strikes(p_user) = 0
$$;

-- Muted students may still vote; banned ones may not.
create function private.can_vote() returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_verified() and private.restriction((select auth.uid())) in ('none', 'muted')
$$;

-- 'pass' | 'hold' (goes to Campus Mods) | 'block' (removed with a strike). Same rules as teaSafetyCheck in core.
create function private.safety_check(p_text text, p_anon boolean) returns text
language sql immutable set search_path = '' as $$
  select case
    when coalesce(p_text, '') ~* '\y(kill yourself|kys)\y' then 'block'
    when p_anon and (coalesce(p_text, '') ~* '(^|\s)@[a-z0-9_.]{2,}'
      or coalesce(p_text, '') ~ '\y(that guy|that girl|this guy|this girl|named|called)\s+[A-Z][a-z]+\s+[A-Z][a-z]+') then 'hold'
    else 'pass'
  end
$$;

create function private.anon_hidden(p_viewer uuid, p_kind text, p_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.anon_blocks where blocker_id = p_viewer and target_kind = p_kind and target_id = p_id::text)
$$;

-- Does this viewer belong to the audience of the post's campus or community?
create function private.in_audience(p public.posts, p_viewer uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select case
    when p.campus_id is not null then p.campus_id = (select campus_id from public.users where id = p_viewer)
    else exists (select 1 from public.community_members m where m.community_id = p.community_id and m.user_id = p_viewer)
  end
$$;

-- The one visibility rule for a post. Authors see their own held and hidden posts. Removed posts are gone for all.
-- Blocks only apply to named posts: hiding anonymous ones would tell the blocker who wrote them.
create function private.post_visible(p public.posts, p_viewer uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select p.status <> 'removed' and (
    p.author_id = p_viewer
    or (p.status = 'live' and not p.under_review
        and private.in_audience(p, p_viewer)
        and (p.is_anon or not private.blocked_between(p_viewer, p.author_id))
        and not private.anon_hidden(p_viewer, 'post', p.id)))
$$;

create function private.visible_post(p_post uuid, p_viewer uuid) returns public.posts
language sql stable security definer set search_path = '' as $$
  select p from public.posts p where p.id = p_post and p.in_feed and private.post_visible(p, p_viewer)
$$;

create function private.story_visible(s public.stories, p_viewer uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select not s.removed and s.expires_at > now() and exists (
    select 1 from public.posts p where p.id = s.post_id and p.status <> 'removed' and (
      s.author_id = p_viewer
      or (p.status = 'live' and not p.under_review and not s.under_review
          and s.campus_id = (select campus_id from public.users where id = p_viewer)
          and not private.blocked_between(p_viewer, s.author_id)
          and not private.anon_hidden(p_viewer, 'story', s.id)
          and (s.audience = 'campus' or exists (select 1 from public.close_connections c where c.owner_id = s.author_id and c.friend_id = p_viewer)))))
$$;

-- A comment is anonymous to students if it was written anonymously, or if it is the post author replying on
-- their own anonymous post (shown as OP, whatever they chose).
create function private.comment_is_anon(c public.comments) returns boolean
language sql stable security definer set search_path = '' as $$
  select c.is_anon or exists (select 1 from public.posts p where p.id = c.post_id and p.is_anon and p.author_id = c.author_id)
$$;

create function private.comment_visible(c public.comments, p_viewer uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select c.status = 'live' and (
    c.author_id = p_viewer
    or (not c.under_review
        and (private.comment_is_anon(c) or not private.blocked_between(p_viewer, c.author_id))
        and not private.anon_hidden(p_viewer, 'comment', c.id)))
$$;

create function private.media_json(m public.post_media) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'kind', m.kind, 'path', m.path, 'ratio', m.ratio, 'alt', m.alt, 'tint', m.tint, 'filter', m.filter, 'blurred', m.blurred,
    'durationSec', m.duration_sec, 'sizeBytes', m.size_bytes, 'seed', nullif(m.seed, false)))
$$;

create function private.poll_json(p_post uuid, p_story uuid, p_viewer uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'options', coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'label', o.label, 'votes', o.n) order by o.position), '[]'::jsonb),
    'total', coalesce(sum(o.n), 0),
    'myChoice', (select v.option_id from public.poll_votes v where v.user_id = p_viewer and (v.post_id = p_post or v.story_id = p_story)))
  from (
    select po.id, po.label, po.position, (select count(*) from public.poll_votes v where v.option_id = po.id)::integer as n
    from public.poll_options po where po.post_id = p_post or po.story_id = p_story
  ) o
$$;

create function private.post_json(p public.posts, p_viewer uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object(
      'id', p.id,
      'kind', p.kind,
      'scope', case when p.campus_id is not null then jsonb_build_object('type', 'campus', 'campusId', p.campus_id)
                    else jsonb_build_object('type', 'community', 'communityId', p.community_id) end,
      'collegeName', p.college_name,
      'topic', p.topic,
      'body', p.body,
      'media', coalesce((select jsonb_agg(private.media_json(m) order by m.position) from public.post_media m where m.post_id = p.id), '[]'::jsonb),
      'createdAt', private.epoch_ms(p.created_at),
      'score', p.score,
      'myVote', coalesce((select value from public.post_votes v where v.post_id = p.id and v.user_id = p_viewer), 0),
      'comments', (select count(*) from public.comments c where c.post_id = p.id and private.comment_visible(c, p_viewer)),
      'saved', exists (select 1 from public.saves s where s.post_id = p.id and s.user_id = p_viewer),
      'collapsed', p.score <= -5,
      'mine', p.author_id = p_viewer,
      'status', case when p.status = 'removed' then 'removed' when p.status = 'held' then 'with_mods' when p.under_review then 'under_review' else 'live' end,
      'eventId', p.event_id,
      'badge', p.badge,
      'seed', nullif(p.seed, false)))
    -- Added after stripping nulls so that myChoice stays an explicit null.
    || case when p.poll_ends_at is null then '{}'::jsonb
            else jsonb_build_object('poll', private.poll_json(p.id, null, p_viewer) || jsonb_build_object('endsAt', private.epoch_ms(p.poll_ends_at))) end
    || jsonb_build_object('author',
         case when p.is_anon then jsonb_build_object('anon', true, 'label', 'Anonymous')
         else (select jsonb_strip_nulls(jsonb_build_object(
                 'anon', false, 'userId', p.author_id, 'name', coalesce(pr.name, 'Student'), 'initials', private.initials(coalesce(pr.name, 'Student')),
                 'tint', case when p.author_id = p_viewer then '#D4FF3A' else '#B49CFF' end,
                 'meta', case when p.campus_id is null and p.author_id <> p_viewer then '' else concat_ws(' · ', pr.year, pr.dept) end,
                 'me', nullif(p.author_id = p_viewer, false)))
               from (select 1) one left join public.profiles pr on pr.user_id = p.author_id)
         end)
$$;

create function private.comments_json(p public.posts, p_viewer uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  with anon_order as (
    -- Numbered over every comment, so hiding one never renumbers the others.
    select author_id, row_number() over (order by min(created_at), author_id) as n
    from public.comments where post_id = p.id and is_anon and author_id <> p.author_id group by author_id
  ), vis as (
    select c.* from public.comments c where c.post_id = p.id and private.comment_visible(c, p_viewer)
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
      'id', c.id, 'postId', c.post_id, 'body', c.body, 'createdAt', private.epoch_ms(c.created_at), 'score', c.score,
      'myVote', coalesce((select value from public.comment_votes v where v.comment_id = c.id and v.user_id = p_viewer), 0),
      'seed', nullif(c.seed, false)))
    || jsonb_build_object(
      'parentId', (select v.id from vis v where v.id = c.parent_id),
      'author', case
        when c.author_id = p.author_id and (p.is_anon or not c.is_anon) then jsonb_build_object('kind', 'op')
        when c.is_anon then jsonb_build_object('kind', 'anon', 'label', 'Anon ' || coalesce((select a.n from anon_order a where a.author_id = c.author_id),
             (select count(*) + 1 from anon_order)))
        else (select jsonb_build_object('kind', 'named', 'userId', c.author_id, 'name', coalesce(pr.name, 'Student'),
                'initials', private.initials(coalesce(pr.name, 'Student')),
                'tint', case when c.author_id = p_viewer then '#D4FF3A' else '#B49CFF' end,
                'meta', case when p.campus_id is null then '' else concat_ws(' · ', pr.year, pr.dept) end)
              from (select 1) one left join public.profiles pr on pr.user_id = c.author_id)
        end)
    order by c.created_at, c.id), '[]'::jsonb)
  from vis c
$$;

-- ---------------------------------------------------------------------------
-- Storage: private bucket. Upload only into a slot the database gave you; read mirrors post and story visibility.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('tea-media', 'tea-media', false, 52428800, array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'video/mp4', 'video/quicktime', 'video/webm'])
on conflict (id) do nothing;

create function private.tea_can_upload(p_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.tea_uploads where path = p_name and user_id = (select auth.uid()) and used_at is null)
$$;

create function private.tea_can_see_media(p_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.tea_can_upload(p_name)
    or exists (select 1 from public.post_media m join public.posts p on p.id = m.post_id
               where m.path = p_name and p.in_feed and private.post_visible(p, (select auth.uid())))
    or exists (select 1 from public.post_media m join public.stories s on s.media_id = m.id
               where m.path = p_name and private.story_visible(s, (select auth.uid())))
$$;

create policy tea_media_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'tea-media' and private.tea_can_upload(name));
create policy tea_media_read on storage.objects for select to authenticated
  using (bucket_id = 'tea-media' and private.tea_can_see_media(name));
create policy tea_media_delete_unused on storage.objects for delete to authenticated
  using (bucket_id = 'tea-media' and private.tea_can_upload(name));

create function public.tea_new_upload(p_content_type text) returns text
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_poster(); ext text; p text;
begin
  ext := case p_content_type when 'image/jpeg' then 'jpg' when 'image/png' then 'png' when 'image/webp' then 'webp' when 'image/heic' then 'heic'
                             when 'video/mp4' then 'mp4' when 'video/quicktime' then 'mov' when 'video/webm' then 'webm' end;
  if ext is null then raise exception 'invalid_media' using errcode = 'P0001'; end if;
  if (select count(*) from public.tea_uploads where user_id = uid and used_at is null and created_at > now() - interval '1 hour') >= 30 then
    raise exception 'rate_limited' using errcode = 'P0001';
  end if;
  p := 'p/' || gen_random_uuid()::text || '.' || ext;
  insert into public.tea_uploads (path, user_id) values (p, uid);
  return p;
end $$;

-- ---------------------------------------------------------------------------
-- Feed and posts
-- ---------------------------------------------------------------------------
create function public.tea_feed(p_scope text, p_scope_id uuid, p_sort text, p_topic text default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user(); posts jsonb; official jsonb;
begin
  with rows as (
    select p as post, (p.status <> 'live' or p.under_review) as pinned, p.created_at, p.score
    from public.posts p
    where p.in_feed
      and case when p_scope = 'campus' then p.campus_id = p_scope_id and p_scope_id = private.my_campus()
               else p.community_id = p_scope_id and exists (select 1 from public.community_members m where m.community_id = p_scope_id and m.user_id = uid) end
      and (p_topic is null or p_topic = 'All' or p.topic = p_topic)
      and private.post_visible(p, uid)
  ), ranked as (
    -- Own held and hidden posts first and unranked. Hot: (score + 2) / (hours + 2) ^ 1.5.
    select r.post, row_number() over (order by r.pinned desc,
      case when not r.pinned and p_sort = 'hot' then (r.score + 2) / power(greatest(0, extract(epoch from (now() - r.created_at)) / 3600.0) + 2, 1.5) end desc nulls last,
      r.created_at desc) as pos
    from rows r
    order by pos
    limit 100
  )
  select coalesce(jsonb_agg(private.post_json(ranked.post, uid) order by ranked.pos), '[]'::jsonb) into posts from ranked;

  if p_scope = 'campus' and p_scope_id = private.my_campus() then
    select jsonb_strip_nulls(jsonb_build_object('id', n.id, 'title', n.title, 'seed', nullif(n.seed, false))) into official
    from public.official_notices n
    where n.campus_id = p_scope_id and n.urgent and n.created_at <= now() and (n.expires_at is null or n.expires_at > now())
    order by n.created_at desc limit 1;
  end if;
  return jsonb_build_object('posts', posts, 'official', official, 'fetchedAt', private.epoch_ms(now()));
end $$;

create function public.tea_count_new(p_scope text, p_scope_id uuid, p_topic text, p_since_ms bigint) returns integer
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return (select count(*)::integer from public.posts p
    where p.in_feed and p.status = 'live' and not p.under_review and p.author_id <> uid
      and case when p_scope = 'campus' then p.campus_id = p_scope_id else p.community_id = p_scope_id end
      and p.created_at >= to_timestamp((p_since_ms + 1) / 1000.0)
      and (p_topic is null or p_topic = 'All' or p.topic = p_topic)
      and private.post_visible(p, uid));
end $$;

create function public.tea_post(p_post uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user(); p public.posts;
begin
  p := private.visible_post(p_post, uid);
  if p.id is null then return null; end if;
  return jsonb_build_object('post', private.post_json(p, uid), 'comments', private.comments_json(p, uid));
end $$;

-- The media row behind a photo, for sending it in a DM. Null if the caller cannot see the post.
create function public.tea_media_id(p_post uuid, p_index integer) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  if (private.visible_post(p_post, uid)).id is null then return null; end if;
  return (select id from public.post_media where post_id = p_post order by position offset greatest(p_index, 0) limit 1);
end $$;

-- p_input mirrors NewPostInput. Media entries carry the upload slot 'path'. With p_check_only nothing is written,
-- so the app can learn about a refusal before uploading large files.
create function public.tea_create_post(p_input jsonb, p_check_only boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := private.require_user();
  me public.users;
  com public.communities;
  is_community boolean := p_input -> 'scope' ->> 'type' = 'community';
  scope_id uuid;
  anon boolean := coalesce((p_input ->> 'anon')::boolean, false);
  body text := left(btrim(coalesce(p_input ->> 'body', '')), 1000);
  topic text := btrim(coalesce(p_input ->> 'topic', ''));
  media jsonb := coalesce(p_input -> 'media', '[]'::jsonb);
  has_poll boolean := jsonb_typeof(p_input -> 'poll') = 'object';
  opts text[] := '{}';
  hours numeric;
  to_story boolean;
  to_feed boolean := not coalesce((p_input ->> 'storyOnly')::boolean, false);
  audience text := case when p_input ->> 'audience' = 'close' then 'close' else 'campus' end;
  n_media integer;
  m record;
  v_kind text; v_path text; v_dur numeric; v_size bigint; v_mime text;
  verdict text;
  p public.posts;
  mid uuid; sid uuid; last_story uuid;
  strike_id uuid;
begin
  if not private.is_verified() then return jsonb_build_object('ok', false, 'reason', 'not_verified'); end if;
  if private.restriction(uid) <> 'none' then
    return jsonb_build_object('ok', false, 'reason', 'muted', 'mutedUntil', private.epoch_ms(private.restricted_until(uid)));
  end if;
  if anon and not private.anon_unlocked(uid) then return jsonb_build_object('ok', false, 'reason', 'anon_locked'); end if;
  if jsonb_typeof(media) <> 'array' then raise exception 'invalid_media' using errcode = 'P0001'; end if;
  n_media := jsonb_array_length(media);
  if n_media > 10 then return jsonb_build_object('ok', false, 'reason', 'too_many_photos'); end if;
  if body = '' and n_media = 0 then return jsonb_build_object('ok', false, 'reason', 'empty'); end if;
  if has_poll then
    select coalesce(array_agg(btrim(x) order by i), '{}') into opts
    from jsonb_array_elements_text(p_input -> 'poll' -> 'options') with ordinality as o(x, i) where btrim(x) <> '';
    hours := (p_input -> 'poll' ->> 'endsInHours')::numeric;
    if cardinality(opts) not between 2 and 4 or (select count(distinct lower(x)) from unnest(opts) x) <> cardinality(opts)
       or exists (select 1 from unnest(opts) x where char_length(x) > 80) or hours is null or hours <= 0 or hours > 168 then
      return jsonb_build_object('ok', false, 'reason', 'bad_poll');
    end if;
  end if;

  to_story := coalesce((p_input ->> 'storyOnly')::boolean, false) or coalesce((p_input ->> 'alsoStory')::boolean, false);
  if to_story and anon then return jsonb_build_object('ok', false, 'reason', 'anon_story'); end if;
  if to_story and is_community then return jsonb_build_object('ok', false, 'reason', 'community_story'); end if;
  if not to_feed and n_media = 0 then return jsonb_build_object('ok', false, 'reason', 'no_destination'); end if;
  to_story := to_story and n_media > 0;

  -- Declared video limits. Stories: 15 s. Feed: 60 s. Both: 50 MB.
  for m in select x from jsonb_array_elements(media) as t(x) loop
    if coalesce(m.x ->> 'kind', '') not in ('image', 'video') then raise exception 'invalid_media' using errcode = 'P0001'; end if;
    if m.x ->> 'kind' = 'video' then
      v_dur := (m.x ->> 'durationSec')::numeric;
      if v_dur is null or v_dur < 0 then raise exception 'invalid_media' using errcode = 'P0001'; end if;
      if (to_story and v_dur > 15) or (to_feed and v_dur > 60) then return jsonb_build_object('ok', false, 'reason', 'video_too_long'); end if;
      if coalesce((m.x ->> 'sizeBytes')::bigint, 0) > 52428800 then return jsonb_build_object('ok', false, 'reason', 'video_too_big'); end if;
    end if;
  end loop;

  select * into me from public.users where id = uid;
  scope_id := (p_input -> 'scope' ->> case when is_community then 'communityId' else 'campusId' end)::uuid;
  if me.campus_id is null then return jsonb_build_object('ok', false, 'reason', 'not_verified'); end if;
  if is_community then
    select c.* into com from public.communities c join public.community_members cm on cm.community_id = c.id and cm.user_id = uid where c.id = scope_id;
    if com.id is null then return jsonb_build_object('ok', false, 'reason', 'not_verified'); end if;
    if not (topic = any (com.tags)) then raise exception 'invalid_topic' using errcode = 'P0001'; end if;
  else
    if scope_id is distinct from me.campus_id then return jsonb_build_object('ok', false, 'reason', 'not_verified'); end if;
    if not to_feed then topic := 'Random';
    elsif topic not in ('Academics', 'Placements', 'Hostel & PG', 'Canteen', 'Events', 'Rant', 'Random') then
      raise exception 'invalid_topic' using errcode = 'P0001';
    end if;
  end if;
  if p_check_only then return jsonb_build_object('ok', true); end if;

  -- Every file must be an unused upload slot of the caller with an object in it. Size and type come from storage.
  for m in select x from jsonb_array_elements(media) as t(x) loop
    v_path := m.x ->> 'path';
    v_kind := m.x ->> 'kind';
    perform 1 from public.tea_uploads u where u.path = v_path and u.user_id = uid and u.used_at is null for update;
    if not found then raise exception 'invalid_media' using errcode = 'P0001'; end if;
    select (o.metadata ->> 'size')::bigint, o.metadata ->> 'mimetype' into v_size, v_mime
    from storage.objects o where o.bucket_id = 'tea-media' and o.name = v_path;
    if v_size is null or coalesce(v_mime, '') not like v_kind || '/%' then raise exception 'invalid_media' using errcode = 'P0001'; end if;
    if v_size > 52428800 then return jsonb_build_object('ok', false, 'reason', 'video_too_big'); end if;
  end loop;
  if (select count(distinct x ->> 'path') from jsonb_array_elements(media) x) <> n_media then raise exception 'invalid_media' using errcode = 'P0001'; end if;

  -- The check reads everything the student typed.
  verdict := private.safety_check(concat_ws(E'\n', body, array_to_string(opts, E'\n'),
    (select string_agg(x ->> 'alt', E'\n') from jsonb_array_elements(media) x)), anon);

  insert into public.posts (author_id, author_campus_id, campus_id, community_id, college_name, is_anon, kind, topic, body, in_feed, status, hold_rule, poll_ends_at)
  values (uid, me.campus_id,
    case when is_community then null else scope_id end,
    case when is_community then scope_id end,
    case when is_community then (select name from public.campuses where id = me.campus_id) end,
    anon,
    case when has_poll then 'poll' when n_media > 1 then 'carousel' when media -> 0 ->> 'kind' = 'video' then 'video' when n_media = 1 then 'photo' else 'text' end,
    topic, body, to_feed,
    case verdict when 'hold' then 'held' when 'block' then 'removed' else 'live' end,
    case verdict when 'hold' then 'naming_student' when 'block' then 'abuse' end,
    case when has_poll then clock_timestamp() + hours * interval '1 hour' end)
  returning * into p;

  for m in select x, i from jsonb_array_elements(media) with ordinality as t(x, i) order by i loop
    v_path := m.x ->> 'path';
    insert into public.post_media (post_id, position, path, kind, ratio, alt, filter, blurred, duration_sec, size_bytes)
    select p.id, m.i, v_path, m.x ->> 'kind', coalesce((m.x ->> 'ratio')::numeric, 1),
      -- The app falls back to the device file name, which can identify the owner of an anonymous upload.
      case when anon and coalesce(m.x ->> 'alt', '') ~* '\.(jpe?g|png|webp|heic|heif|gif|mp4|mov|webm)\s*$'
           then case m.x ->> 'kind' when 'video' then 'Video' else 'Photo' end
           else left(coalesce(m.x ->> 'alt', ''), 300) end,
      left(m.x ->> 'filter', 40),
      case when anon then coalesce((m.x ->> 'blurred')::boolean, true) else (m.x ->> 'blurred')::boolean end,
      case when m.x ->> 'kind' = 'video' then (m.x ->> 'durationSec')::numeric end,
      (o.metadata ->> 'size')::bigint
    from storage.objects o where o.bucket_id = 'tea-media' and o.name = v_path
    returning id into mid;
    update public.tea_uploads set used_at = now() where path = v_path;
    -- Storage records who uploaded a file. Erase that for anonymous posts.
    if anon then update storage.objects set owner = null, owner_id = null, user_metadata = null where bucket_id = 'tea-media' and name = v_path; end if;
    if to_story and verdict <> 'block' then
      insert into public.stories (author_id, campus_id, post_id, media_id, caption, audience)
      values (uid, me.campus_id, p.id, mid, nullif(body, ''), audience) returning id into last_story;
    end if;
  end loop;

  if has_poll then
    insert into public.poll_options (post_id, position, label) select p.id, i, x from unnest(opts) with ordinality as o(x, i);
  end if;

  if verdict = 'block' then
    insert into public.strikes (user_id, rule, reason, source_kind, source_id, created_at)
    values (uid, 3, 'abuse', 'post', p.id::text, clock_timestamp()) returning id into strike_id;
    perform private.audit('strike.auto', 'post', p.id::text, jsonb_build_object('rule', 'abuse'));
    return jsonb_build_object('ok', false, 'reason', 'removed', 'rule', 'abuse', 'strike', private.active_strikes(uid), 'noticeId', strike_id,
      'mutedUntil', private.epoch_ms(private.restricted_until(uid)));
  end if;

  return jsonb_strip_nulls(jsonb_build_object('storyId', last_story))
    || jsonb_build_object('ok', true, 'post', case when to_feed then private.post_json(p, uid) end,
                          'status', case when verdict = 'hold' then 'with_mods' else 'live' end);
end $$;

-- Author only, while the post is with the Mods. Passing the check again publishes it.
create function public.tea_edit_held_post(p_post uuid, p_body text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); p public.posts; t text := left(btrim(coalesce(p_body, '')), 1000); verdict text;
begin
  if not private.is_verified() then return false; end if;
  select * into p from public.posts where id = p_post and author_id = uid and status = 'held' for update;
  if p.id is null or t = '' then return false; end if;
  verdict := private.safety_check(concat_ws(E'\n', t,
    (select string_agg(label, E'\n') from public.poll_options where post_id = p.id),
    (select string_agg(alt, E'\n') from public.post_media where post_id = p.id)), p.is_anon);
  update public.posts set body = t, status = case when verdict = 'pass' then 'live' else 'held' end,
    hold_rule = case when verdict = 'pass' then null else hold_rule end where id = p.id;
  update public.stories set caption = t where post_id = p.id;
  return true;
end $$;

-- Only your own, named post goes to your story. Returns {ok, storyId} or {ok:false, reason}.
create function public.tea_add_to_story(p_post uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_poster(); p public.posts; m record; sid uuid;
begin
  select * into p from public.posts where id = p_post and author_id = uid and status <> 'removed';
  if p.id is null then return jsonb_build_object('ok', false, 'reason', 'not_yours'); end if;
  if p.is_anon then return jsonb_build_object('ok', false, 'reason', 'anon'); end if;
  for m in select * from public.post_media where post_id = p.id order by position loop
    if m.kind = 'video' and coalesce(m.duration_sec, 0) > 15 then raise exception 'video_too_long' using errcode = 'P0001'; end if;
    insert into public.stories (author_id, campus_id, post_id, media_id, caption)
    values (uid, p.author_campus_id, p.id, m.id, nullif(p.body, '')) returning id into sid;
  end loop;
  if sid is null then return jsonb_build_object('ok', false, 'reason', 'not_yours'); end if;
  return jsonb_build_object('ok', true, 'storyId', sid);
end $$;

-- ---------------------------------------------------------------------------
-- Votes, polls, comments, saves
-- ---------------------------------------------------------------------------
-- Voting the same way again clears the vote.
create function public.tea_vote(p_post uuid, p_value integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); p public.posts; prev integer; nxt integer;
begin
  if p_value not in (-1, 0, 1) then raise exception 'invalid_vote' using errcode = 'P0001'; end if;
  if not private.can_vote() then return jsonb_build_object('ok', false, 'reason', 'not_verified'); end if;
  perform 1 from public.posts where id = p_post for update;
  p := private.visible_post(p_post, uid);
  if p.id is null or p.status <> 'live' then return jsonb_build_object('ok', false, 'reason', 'not_verified'); end if;
  select coalesce((select value from public.post_votes where post_id = p_post and user_id = uid), 0) into prev;
  nxt := case when prev = p_value then 0 else p_value end;
  if nxt = 0 then delete from public.post_votes where post_id = p_post and user_id = uid;
  else insert into public.post_votes values (p_post, uid, nxt) on conflict (post_id, user_id) do update set value = excluded.value;
  end if;
  return jsonb_build_object('ok', true, 'score', (select score from public.posts where id = p_post), 'myVote', nxt);
end $$;

create function public.tea_vote_comment(p_comment uuid, p_value integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); c public.comments; prev integer; nxt integer;
begin
  if p_value not in (-1, 0, 1) then raise exception 'invalid_vote' using errcode = 'P0001'; end if;
  select * into c from public.comments where id = p_comment for update;
  if c.id is null or not private.comment_visible(c, uid) or (private.visible_post(c.post_id, uid)).id is null then
    return jsonb_build_object('ok', false, 'score', 0, 'myVote', 0);
  end if;
  if not private.can_vote() then return jsonb_build_object('ok', false, 'score', c.score, 'myVote', 0); end if;
  select coalesce((select value from public.comment_votes where comment_id = p_comment and user_id = uid), 0) into prev;
  nxt := case when prev = p_value then 0 else p_value end;
  if nxt = 0 then delete from public.comment_votes where comment_id = p_comment and user_id = uid;
  else insert into public.comment_votes values (p_comment, uid, nxt) on conflict (comment_id, user_id) do update set value = excluded.value;
  end if;
  return jsonb_build_object('ok', true, 'score', (select score from public.comments where id = p_comment), 'myVote', nxt);
end $$;

-- One choice per person; a second tap changes nothing.
create function public.tea_vote_poll(p_post uuid, p_option uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); p public.posts;
begin
  if not private.can_vote() then return jsonb_build_object('ok', false, 'reason', 'not_verified'); end if;
  p := private.visible_post(p_post, uid);
  if p.id is null or p.status <> 'live' or p.poll_ends_at is null or p.poll_ends_at <= now() then
    return jsonb_build_object('ok', false, 'reason', 'ended');
  end if;
  insert into public.poll_votes (user_id, option_id, post_id)
  select uid, o.id, p.id from public.poll_options o where o.id = p_option and o.post_id = p.id
  on conflict do nothing;
  return jsonb_build_object('ok', true, 'poll', private.poll_json(p.id, null, uid) || jsonb_build_object('endsAt', private.epoch_ms(p.poll_ends_at)));
end $$;

create function public.tea_add_comment(p_post uuid, p_body text, p_anon boolean, p_parent uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); p public.posts; t text := left(btrim(coalesce(p_body, '')), 1000); cid uuid;
begin
  if not private.is_verified() then return jsonb_build_object('ok', false, 'reason', 'not_verified'); end if;
  if private.restriction(uid) <> 'none' then
    return jsonb_build_object('ok', false, 'reason', 'muted', 'mutedUntil', private.epoch_ms(private.restricted_until(uid)));
  end if;
  if t = '' then return jsonb_build_object('ok', false, 'reason', 'empty'); end if;
  if coalesce(p_anon, false) and not private.anon_unlocked(uid) then return jsonb_build_object('ok', false, 'reason', 'anon_locked'); end if;
  p := private.visible_post(p_post, uid);
  if p.id is null or p.status <> 'live' then return jsonb_build_object('ok', false, 'reason', 'empty'); end if;
  if p_parent is not null and not exists (select 1 from public.comments c where c.id = p_parent and c.post_id = p_post and private.comment_visible(c, uid)) then
    return jsonb_build_object('ok', false, 'reason', 'empty');
  end if;
  insert into public.comments (post_id, parent_id, author_id, is_anon, body) values (p_post, p_parent, uid, coalesce(p_anon, false), t) returning id into cid;
  return jsonb_build_object('ok', true, 'comment', (select x from jsonb_array_elements(private.comments_json(p, uid)) x where x ->> 'id' = cid::text));
end $$;

create function public.tea_toggle_save(p_post uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  delete from public.saves where user_id = uid and post_id = p_post;
  if found then return false; end if;
  if (private.visible_post(p_post, uid)).id is null then raise exception 'not_found' using errcode = 'P0001'; end if;
  insert into public.saves (user_id, post_id) values (uid, p_post) on conflict do nothing;
  return true;
end $$;

-- ---------------------------------------------------------------------------
-- Stories
-- ---------------------------------------------------------------------------
create function public.tea_stories() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user(); r jsonb;
begin
  with items as (
    select s.*, private.media_json(m) as media from public.stories s join public.post_media m on m.id = s.media_id
    where (s.author_id = uid or s.campus_id = private.my_campus()) and private.story_visible(s, uid)
  ), groups as (
    select i.author_id, max(i.created_at) as latest,
      jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id', i.id, 'media', i.media, 'caption', i.caption, 'createdAt', private.epoch_ms(i.created_at),
          'audience', i.audience, 'seed', nullif(i.seed, false)))
        || case when exists (select 1 from public.poll_options o where o.story_id = i.id)
             then jsonb_build_object('poll', (private.poll_json(null, i.id, uid) - 'total') || jsonb_strip_nulls(jsonb_build_object('question', i.poll_question)))
             else '{}'::jsonb end
        order by i.created_at) as items
    from items i group by i.author_id
  ), named as (
    select g.*, coalesce(pr.name, 'Student') as name, (g.author_id = uid) as mine,
      (g.author_id = uid or coalesce((select s.seen_at >= g.latest from public.story_seen s where s.user_id = uid and s.author_id = g.author_id), false)) as seen
    from groups g left join public.profiles pr on pr.user_id = g.author_id
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
      'id', author_id, 'userId', author_id,
      'name', case when mine then 'Your story' else name end,
      'firstName', case when mine then 'You' else split_part(name, ' ', 1) end,
      'initials', private.initials(name),
      'tint', case when mine then '#D4FF3A' else '#B49CFF' end,
      'mine', nullif(mine, false)))
    || jsonb_build_object('items', items, 'seen', seen)
    order by mine desc, seen, latest desc), '[]'::jsonb) into r from named;
  return r;
end $$;

create function public.tea_mark_story_seen(p_author uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  insert into public.story_seen (user_id, author_id) select uid, id from public.users where id = p_author
  on conflict (user_id, author_id) do update set seen_at = clock_timestamp();
end $$;

create function public.tea_reply_story(p_story uuid, p_text text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); s public.stories; t text := left(btrim(coalesce(p_text, '')), 500);
begin
  if not private.is_verified() then return jsonb_build_object('ok', false, 'reason', 'not_verified'); end if;
  if private.restriction(uid) <> 'none' then return jsonb_build_object('ok', false, 'reason', 'muted'); end if;
  select * into s from public.stories where id = p_story;
  if s.id is null or not private.story_visible(s, uid) or t = '' then raise exception 'not_found' using errcode = 'P0001'; end if;
  insert into public.story_replies (story_id, sender_id, body) values (s.id, uid, t);
  return jsonb_build_object('ok', true);
end $$;

create function public.tea_vote_story_poll(p_story uuid, p_option uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); s public.stories; n integer;
begin
  if not private.can_vote() then return jsonb_build_object('ok', false); end if;
  select * into s from public.stories where id = p_story;
  if s.id is null or not private.story_visible(s, uid) then return jsonb_build_object('ok', false); end if;
  insert into public.poll_votes (user_id, option_id, story_id)
  select uid, o.id, s.id from public.poll_options o where o.id = p_option and o.story_id = s.id
  on conflict do nothing;
  get diagnostics n = row_count;
  return jsonb_build_object('ok', n = 1);
end $$;

-- For a scheduled job. Reading already hides expired stories; this removes week-old rows with no open report.
create function public.tea_expire_stories() returns integer
language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  delete from public.stories s where s.expires_at < now() - interval '7 days' and not s.under_review
    and not exists (select 1 from public.reports r where r.target_kind = 'story' and r.target_id = s.id::text);
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------------------
-- My status, moderation notices, appeals
-- ---------------------------------------------------------------------------
create function public.tea_my_status() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user(); me public.users;
begin
  select * into me from public.users where id = uid;
  return jsonb_build_object(
    'karma', me.karma,
    'accountAgeDays', greatest(0, floor(extract(epoch from (now() - me.created_at)) / 86400))::integer,
    'strikes', private.active_strikes(uid),
    'anonUnlocked', private.anon_unlocked(uid),
    'canVote', private.can_vote(),
    'canPost', private.can_post(),
    'mutedUntil', private.epoch_ms(private.restricted_until(uid)));
end $$;

create function public.tea_my_moderation() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user(); r jsonb; until timestamptz;
begin
  with s as (
    select s.*, a.status as appeal_status,
      -- The screen opens a post, so a comment strike points at the comment's post.
      coalesce(case when s.source_kind = 'comment' then (select c.post_id::text from public.comments c where c.id::text = s.source_id) end, s.source_id, '') as post_ref, row_number() over (order by s.created_at, s.id) as nth
    from public.strikes s left join public.appeals a on a.strike_id = s.id
    where s.user_id = uid and s.expires_at > now()
  )
  select coalesce(jsonb_agg(
      case when s.appeal_status in ('restored', 'upheld')
        then jsonb_build_object('id', s.id, 'kind', 'appeal_decided', 'postId', s.post_ref, 'at', private.epoch_ms(s.created_at), 'outcome', s.appeal_status)
        else jsonb_build_object('id', s.id, 'kind', 'removed', 'postId', s.post_ref, 'at', private.epoch_ms(s.created_at), 'strike', s.nth,
          'rule', case s.reason when 'naming' then 'naming_student' else s.reason end, 'appeal', case when s.appeal_status = 'pending' then 'pending' else 'available' end)
      end order by s.created_at, s.id), '[]'::jsonb) into r
  from s
  where (s.revoked_at is null or s.appeal_status = 'restored')
    and not exists (select 1 from public.notice_dismissals d where d.user_id = uid and d.notice_id = s.id);
  until := private.restricted_until(uid);
  if until is not null then
    r := r || jsonb_build_array(jsonb_build_object('id', 'muted', 'kind', 'muted', 'until', private.epoch_ms(until), 'strike', private.active_strikes(uid)));
  end if;
  return r;
end $$;

-- Once per removal, decided by ops. Anything else is silently ignored, like the mock.
create function public.tea_appeal(p_notice uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  perform 1 from public.strikes where id = p_notice and user_id = uid and revoked_at is null and expires_at > now() and appealed_at is null for update;
  if not found then return; end if;
  insert into public.appeals (strike_id, user_id) values (p_notice, uid) on conflict (strike_id) do nothing;
  update public.strikes set appealed_at = now() where id = p_notice;
end $$;

create function public.tea_dismiss_notice(p_notice uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  insert into public.notice_dismissals (user_id, notice_id) select uid, id from public.strikes where id = p_notice and user_id = uid
  on conflict do nothing;
end $$;

-- ---------------------------------------------------------------------------
-- Communities (cross-college)
-- ---------------------------------------------------------------------------
create function private.community_json(c public.communities, p_viewer uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object('seed', nullif(c.seed, false))) || jsonb_build_object(
    'id', c.id, 'name', c.name, 'tags', to_jsonb(c.tags), 'tint', c.tint,
    'colleges', (select count(distinct u.campus_id) from public.community_members m join public.users u on u.id = m.user_id where m.community_id = c.id),
    'members', (select count(*) from public.community_members m where m.community_id = c.id),
    'newPosts', (select count(*) from public.posts p where p.community_id = c.id and p.in_feed and p.status = 'live' and not p.under_review and p.created_at > now() - interval '24 hours'),
    'joined', exists (select 1 from public.community_members m where m.community_id = c.id and m.user_id = p_viewer))
$$;

create function public.tea_communities() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return (select coalesce(jsonb_agg(private.community_json(c, uid) order by c.created_at, c.name), '[]'::jsonb) from public.communities c);
end $$;

create function public.tea_community(p_community uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return (select private.community_json(c, uid) from public.communities c where c.id = p_community);
end $$;

-- Verified only; returns null otherwise.
create function public.tea_set_membership(p_community uuid, p_join boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  if not private.is_verified() then return null; end if;
  if p_join then
    insert into public.community_members (community_id, user_id) select id, uid from public.communities where id = p_community on conflict do nothing;
  else
    delete from public.community_members where community_id = p_community and user_id = uid;
  end if;
  return public.tea_community(p_community);
end $$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------
-- Storage policies run as the signed-in user.
grant execute on function private.tea_can_upload(text), private.tea_can_see_media(text) to authenticated;
grant execute on function
  public.tea_new_upload(text), public.tea_feed(text, uuid, text, text), public.tea_count_new(text, uuid, text, bigint), public.tea_post(uuid),
  public.tea_media_id(uuid, integer), public.tea_create_post(jsonb, boolean), public.tea_edit_held_post(uuid, text), public.tea_add_to_story(uuid),
  public.tea_vote(uuid, integer), public.tea_vote_comment(uuid, integer), public.tea_vote_poll(uuid, uuid), public.tea_add_comment(uuid, text, boolean, uuid),
  public.tea_toggle_save(uuid), public.tea_stories(), public.tea_mark_story_seen(uuid), public.tea_reply_story(uuid, text),
  public.tea_vote_story_poll(uuid, uuid), public.tea_my_status(), public.tea_my_moderation(), public.tea_appeal(uuid), public.tea_dismiss_notice(uuid),
  public.tea_communities(), public.tea_community(uuid), public.tea_set_membership(uuid, boolean)
to authenticated;
grant execute on function public.tea_expire_stories() to service_role;
