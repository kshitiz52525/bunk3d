-- Discover: Spark (people), Radar (places and meetups) and location sharing. HANDOFF section 4, "Discover".
-- Spark is not dating. Verified 18+ students only, off by default. Invites: 3 a day (India calendar day),
-- declines are silent. Location: ghost mode on by default, per person, 15/30/60 minutes, snapped to about 150 m
-- BEFORE it is stored (a check constraint refuses any other value), readable only by the picked people while live.
--
-- Tables that carry people's actions (actions, invites, meetups, join requests) have no client grants at all:
-- they are read and written only through the functions below.

-- Campus map centre (shared table). Null until set; Radar then centres on the campus's spots.
alter table public.campuses add column if not exists lat double precision check (lat between -90 and 90);
alter table public.campuses add column if not exists lng double precision check (lng between -180 and 180);

-- ---------------------------------------------------------------------------
-- Approximate location: the same grid as packages/core approximateLocation (about 150 m, cell centre).
-- ---------------------------------------------------------------------------
create function private.snap_lat(p_lat double precision) returns double precision
language sql immutable set search_path = '' as $$
  select floor(((floor(p_lat / (150::float8 / 111320)) + 0.5) * (150::float8 / 111320)) * 1000000 + 0.5) / 1000000
$$;

create function private.snap_lng(p_lat double precision, p_lng double precision) returns double precision
language sql immutable set search_path = '' as $$
  select floor(((floor(p_lng / s.step) + 0.5) * s.step) * 1000000 + 0.5) / 1000000
  from (select 150::float8 / (111320 * greatest(0.01::float8,
          cos(radians((floor(p_lat / (150::float8 / 111320)) + 0.5) * (150::float8 / 111320))))) as step) s
$$;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.spark_prefs (
  user_id uuid primary key references public.users (id) on delete cascade,
  discover_on boolean not null default false,
  intents text[] not null default array['Friends', 'Study'] check (intents <@ array['Friends', 'Study', 'Sports', 'Events', 'Hangouts']),
  year_pref text not null default 'any' check (year_pref in ('any', 'plusminus1', 'same')),
  scope text not null default 'campus' check (scope in ('campus', 'nearby')),
  priority text not null default 'anyone' check (priority in ('anyone', 'clubs')),
  paused_until timestamptz,
  looking_for text not null default '' check (char_length(looking_for) <= 100),
  seed boolean not null default false,
  updated_at timestamptz not null default now()
);

-- Pass and connect. A connection is 'connect' in both directions. Nobody can read what others did about them.
create table public.spark_actions (
  user_id uuid not null references public.users (id) on delete cascade,
  target_id uuid not null references public.users (id) on delete cascade,
  kind text not null check (kind in ('pass', 'connect')),
  created_at timestamptz not null default now(),
  primary key (user_id, target_id),
  check (user_id <> target_id)
);
create index spark_actions_target_idx on public.spark_actions (target_id);

create table public.spots (
  id uuid primary key default gen_random_uuid(),
  campus_id uuid not null references public.campuses (id) on delete cascade,
  slug text not null check (slug ~ '^[a-z0-9-]{2,40}$'),
  name text not null check (char_length(name) between 2 and 80),
  category text not null check (category in ('Food', 'Study', 'Sports', 'Hangouts')),
  cat_label text not null,
  lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180),
  tint text not null default '#FFB547' check (tint ~ '^#[0-9A-Fa-f]{6}$'),
  hours text not null default '',
  price_band text,
  on_campus boolean not null default false,
  busy_label text not null default '',
  busy_note text not null default '',
  deal_title text,
  active boolean not null default true,
  seed boolean not null default false,
  created_at timestamptz not null default now(),
  unique (campus_id, slug)
);

create table public.spot_tags (
  spot_id uuid not null references public.spots (id) on delete cascade,
  label text not null check (char_length(label) between 2 and 30),
  position smallint not null default 0,
  primary key (spot_id, label)
);

create table public.spot_tag_votes (
  spot_id uuid not null,
  label text not null,
  user_id uuid not null references public.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (spot_id, label, user_id),
  foreign key (spot_id, label) references public.spot_tags (spot_id, label) on delete cascade
);

create table public.spot_saves (
  user_id uuid not null references public.users (id) on delete cascade,
  spot_id uuid not null references public.spots (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, spot_id)
);

create table public.spark_invites (
  id uuid primary key default gen_random_uuid(),
  from_id uuid not null references public.users (id) on delete cascade,
  to_id uuid not null references public.users (id) on delete cascade,
  plan text not null check (char_length(plan) between 1 and 60),
  spot_id uuid references public.spots (id) on delete set null,
  spot_name text not null check (char_length(spot_name) between 1 and 80),
  when_text text not null check (char_length(when_text) between 1 and 40),
  message text check (char_length(message) <= 140),
  sent_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '48 hours',
  reply_kind text check (reply_kind in ('accept', 'suggest', 'decline')),
  suggested_time text check (char_length(suggested_time) <= 40),
  replied_at timestamptz,
  seed boolean not null default false,
  check (from_id <> to_id)
);
create index spark_invites_from_idx on public.spark_invites (from_id, sent_at);
create index spark_invites_to_idx on public.spark_invites (to_id, sent_at);

create table public.meetups (
  id uuid primary key default gen_random_uuid(),
  campus_id uuid not null references public.campuses (id) on delete cascade,
  host_id uuid not null references public.users (id) on delete cascade,
  spot_id uuid not null references public.spots (id) on delete cascade,
  title text not null check (char_length(title) between 1 and 60),
  description text check (char_length(description) <= 300),
  -- The finer point inside the public spot ("pod 4"). Only the host and approved people, 1 hour before.
  exact_spot text not null check (char_length(exact_spot) between 1 and 120),
  starts_at timestamptz not null,
  duration_hours integer not null check (duration_hours between 1 and 12),
  visibility text not null check (visibility in ('campus', 'clubs', 'close')),
  max_people integer not null check (max_people between 2 and 30),
  cancelled_at timestamptz,
  seed boolean not null default false,
  created_at timestamptz not null default now()
);
create index meetups_campus_idx on public.meetups (campus_id, starts_at);
create index meetups_spot_idx on public.meetups (spot_id);

create table public.meetup_members (
  meetup_id uuid not null references public.meetups (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  state text not null default 'pending' check (state in ('pending', 'approved', 'declined')),
  requested_at timestamptz not null default now(),
  decided_at timestamptz,
  primary key (meetup_id, user_id)
);
create index meetup_members_user_idx on public.meetup_members (user_id);

create table public.location_prefs (
  user_id uuid primary key references public.users (id) on delete cascade,
  ghost boolean not null default true
);

-- One running share per person. Only the snapped point exists anywhere.
create table public.location_shares (
  owner_id uuid primary key references public.users (id) on delete cascade,
  lat double precision not null check (lat between -90.01 and 90.01),
  lng double precision not null check (lng between -180.01 and 180.01),
  started_at timestamptz not null default now(),
  expires_at timestamptz not null,
  constraint location_shares_approximate_only check (lat = private.snap_lat(lat) and lng = private.snap_lng(lat, lng)),
  constraint location_shares_max_one_hour check (expires_at <= now() + interval '60 minutes')
);
create index location_shares_expiry_idx on public.location_shares (expires_at);

create table public.location_share_viewers (
  owner_id uuid not null references public.location_shares (owner_id) on delete cascade,
  viewer_id uuid not null references public.users (id) on delete cascade,
  primary key (owner_id, viewer_id),
  check (owner_id <> viewer_id)
);
create index location_share_viewers_viewer_idx on public.location_share_viewers (viewer_id);

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
-- Verified, 18 or over (India date), not banned or removed.
create function private.spark_eligible(p_uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.users u join public.user_private p on p.user_id = u.id
    where u.id = p_uid and u.verified_status = 'verified'
      and p.dob <= ((now() at time zone 'Asia/Kolkata')::date - interval '18 years')::date
  ) and private.restriction(p_uid) not in ('banned', 'removed')
$$;

create function private.has_discover(p_uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select discover_on from public.spark_prefs where user_id = p_uid), false) and private.spark_eligible(p_uid)
$$;

-- May `p_other` be shown to / contacted by `p_me` in Spark right now?
create function private.spark_reachable(p_me uuid, p_other uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_me <> p_other
    and exists (select 1 from public.users a join public.users b on b.campus_id = a.campus_id where a.id = p_me and b.id = p_other)
    and exists (select 1 from public.profiles where user_id = p_other)
    and not private.blocked_between(p_me, p_other)
    and private.has_discover(p_other)
    and coalesce((select paused_until is null or paused_until <= now() from public.spark_prefs where user_id = p_other), false)
$$;

create function private.connected(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.spark_actions where user_id = a and target_id = b and kind = 'connect')
     and exists (select 1 from public.spark_actions where user_id = b and target_id = a and kind = 'connect')
     and not private.blocked_between(a, b)
$$;

-- The single rule for reading someone else's location. Used by the table policy and the function.
create function private.sees_location(p_owner uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null
    and exists (select 1 from public.location_shares s join public.location_share_viewers v on v.owner_id = s.owner_id
                where s.owner_id = p_owner and s.expires_at > now() and v.viewer_id = (select auth.uid()))
    and not private.blocked_between(p_owner, (select auth.uid()))
$$;

create function private.disc_epoch_ms(t timestamptz) returns bigint
language sql immutable set search_path = '' as $$ select floor(extract(epoch from t) * 1000)::bigint $$;

create function private.disc_initials(p_name text) returns text
language sql immutable set search_path = '' as $$
  select upper(coalesce(left(w[1], 1) || case when cardinality(w) > 1 then left(w[cardinality(w)], 1) else substr(w[1], 2, 1) end, 'ST'))
  from (select regexp_split_to_array(btrim(coalesce(nullif(btrim(p_name), ''), 'Student')), '\s+') as w) x
$$;

create function private.disc_tint_for(p_id uuid) returns text
language sql immutable set search_path = '' as $$
  select (array['#D4FF3A', '#B49CFF', '#FF6B9A', '#5CC8FF', '#FFB547'])[1 + (abs(hashtext(p_id::text)::bigint) % 5)::int]
$$;

create function private.disc_year_label(p_year text) returns text
language sql immutable set search_path = '' as $$
  select case when p_year ~ '^[1-9](st|nd|rd|th)$' then p_year || ' yr' else coalesce(p_year, '') end
$$;

create function private.disc_metres(lat1 double precision, lng1 double precision, lat2 double precision, lng2 double precision) returns double precision
language sql immutable set search_path = '' as $$
  select 2 * 6371000 * asin(sqrt(power(sin(radians(lat2 - lat1) / 2), 2)
    + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2)))
$$;

create function private.disc_campus_center(p_campus uuid) returns table (lat double precision, lng double precision)
language sql stable security definer set search_path = '' as $$
  select coalesce(c.lat, (select avg(s.lat) from public.spots s where s.campus_id = c.id and s.active), 0),
         coalesce(c.lng, (select avg(s.lng) from public.spots s where s.campus_id = c.id and s.active), 0)
  from public.campuses c where c.id = p_campus
$$;

-- "on campus" or "1.2 km"; null when the campus has no map point.
create function private.disc_distance_text(p_spot public.spots) returns text
language sql stable security definer set search_path = '' as $$
  select case
    when p_spot.on_campus then 'on campus'
    when c.lat is null or c.lng is null then null
    when private.disc_metres(c.lat, c.lng, p_spot.lat, p_spot.lng) < 400 then 'on campus'
    else to_char(private.disc_metres(c.lat, c.lng, p_spot.lat, p_spot.lng) / 1000, 'FM99990.0') || ' km'
  end
  from public.campuses c where c.id = p_spot.campus_id
$$;

create function private.can_see_meetup(p_meetup uuid, p_uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.meetups m join public.users u on u.id = p_uid
    where m.id = p_meetup and m.cancelled_at is null and u.campus_id = m.campus_id and u.verified_status = 'verified'
      and (m.host_id = p_uid or (
        not private.blocked_between(p_uid, m.host_id)
        and private.restriction(m.host_id) not in ('banned', 'removed')
        and (m.visibility = 'campus'
          or exists (select 1 from public.meetup_members mm where mm.meetup_id = m.id and mm.user_id = p_uid)
          or (m.visibility = 'close' and private.connected(p_uid, m.host_id))
          or (m.visibility = 'clubs' and exists (
                select 1 from public.club_members a join public.club_members b on b.club_id = a.club_id
                where a.user_id = p_uid and b.user_id = m.host_id and a.state = 'joined' and b.state = 'joined')))))
  )
$$;

create function private.meetup_going(p_meetup uuid) returns integer
language sql stable security definer set search_path = '' as $$
  select 1 + (select count(*)::integer from public.meetup_members mm join public.meetups m on m.id = mm.meetup_id
              where mm.meetup_id = p_meetup and mm.state = 'approved' and mm.user_id <> m.host_id)
$$;

-- Meetups still to end that the caller may see, as summaries. Public area only, never the exact spot.
create function private.live_meetups(p_uid uuid, p_spot uuid default null) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', m.id, 'title', m.title, 'area', s.name, 'hostName', coalesce(p.name, 'Student'), 'visibility', m.visibility,
      'startsAt', private.disc_epoch_ms(m.starts_at), 'durationHours', m.duration_hours, 'going', private.meetup_going(m.id),
      'max', m.max_people, 'tint', private.disc_tint_for(m.id), 'lat', s.lat, 'lng', s.lng, 'seed', m.seed
    ) order by m.starts_at, m.id), '[]'::jsonb)
  from public.meetups m
  join public.spots s on s.id = m.spot_id
  left join public.profiles p on p.user_id = m.host_id
  where m.campus_id = (select campus_id from public.users where id = p_uid)
    and (p_spot is null or m.spot_id = p_spot)
    and m.starts_at + make_interval(hours => m.duration_hours) > now()
    and private.can_see_meetup(m.id, p_uid)
$$;

create function private.my_spot(p_id text) returns public.spots
language plpgsql stable security definer set search_path = '' as $$
declare s public.spots;
begin
  select * into s from public.spots where id::text = p_id and active and campus_id = private.my_campus();
  if not found then raise exception 'Not found' using errcode = 'P0001'; end if;
  return s;
end $$;

-- ---------------------------------------------------------------------------
-- Row level security. Writes only through functions.
-- ---------------------------------------------------------------------------
alter table public.spark_prefs enable row level security;
alter table public.spark_actions enable row level security;
alter table public.spark_invites enable row level security;
alter table public.spots enable row level security;
alter table public.spot_tags enable row level security;
alter table public.spot_tag_votes enable row level security;
alter table public.spot_saves enable row level security;
alter table public.meetups enable row level security;
alter table public.meetup_members enable row level security;
alter table public.location_prefs enable row level security;
alter table public.location_shares enable row level security;
alter table public.location_share_viewers enable row level security;

create policy spark_prefs_read_own on public.spark_prefs for select to authenticated using (user_id = (select auth.uid()));
create policy spots_read_campus on public.spots for select to authenticated using (active and campus_id = private.my_campus());
create policy spot_tags_read_campus on public.spot_tags for select to authenticated
  using (exists (select 1 from public.spots s where s.id = spot_id));
create policy spot_tag_votes_read_own on public.spot_tag_votes for select to authenticated using (user_id = (select auth.uid()));
create policy spot_saves_read_own on public.spot_saves for select to authenticated using (user_id = (select auth.uid()));
create policy location_prefs_read_own on public.location_prefs for select to authenticated using (user_id = (select auth.uid()));
create policy location_shares_read on public.location_shares for select to authenticated
  using (owner_id = (select auth.uid()) or private.sees_location(owner_id));
create policy location_share_viewers_read_own on public.location_share_viewers for select to authenticated
  using (owner_id = (select auth.uid()));

grant select on public.spark_prefs, public.spots, public.spot_tags, public.spot_tag_votes, public.spot_saves,
  public.location_prefs, public.location_shares, public.location_share_viewers to authenticated;

-- ---------------------------------------------------------------------------
-- Spark: prefs, deck, pass, connect
-- ---------------------------------------------------------------------------
create function public.spark_prefs_get() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); p public.spark_prefs;
begin
  insert into public.spark_prefs (user_id) values (uid) on conflict do nothing;
  select * into p from public.spark_prefs where user_id = uid;
  return jsonb_build_object(
    'discoverOn', p.discover_on and private.spark_eligible(uid), 'intents', to_jsonb(p.intents), 'year', p.year_pref,
    'scope', p.scope, 'priority', p.priority,
    'pausedUntil', case when p.paused_until > now() then private.disc_epoch_ms(p.paused_until) end,
    'eligible', private.spark_eligible(uid));
end $$;

-- Patch keys as in the contract. discoverOn only sticks for verified 18+.
create function public.spark_prefs_update(p_patch jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); v_intents text[]; v_until timestamptz;
begin
  insert into public.spark_prefs (user_id) values (uid) on conflict do nothing;
  if p_patch ? 'intents' then
    select coalesce(array_agg(distinct x), '{}') into v_intents from jsonb_array_elements_text(p_patch -> 'intents') x;
    if not (v_intents <@ array['Friends', 'Study', 'Sports', 'Events', 'Hangouts']) then
      raise exception 'invalid_selection' using errcode = 'P0001';
    end if;
  end if;
  if (p_patch ? 'year' and coalesce(p_patch ->> 'year', '') not in ('any', 'plusminus1', 'same'))
     or (p_patch ? 'scope' and coalesce(p_patch ->> 'scope', '') not in ('campus', 'nearby'))
     or (p_patch ? 'priority' and coalesce(p_patch ->> 'priority', '') not in ('anyone', 'clubs'))
     or (p_patch ? 'discoverOn' and jsonb_typeof(p_patch -> 'discoverOn') <> 'boolean') then
    raise exception 'invalid_selection' using errcode = 'P0001';
  end if;
  if p_patch ? 'pausedUntil' and jsonb_typeof(p_patch -> 'pausedUntil') = 'number' then
    -- "Pause for a week": never further out than 30 days.
    v_until := least(to_timestamp((p_patch ->> 'pausedUntil')::numeric / 1000.0), now() + interval '30 days');
  end if;
  update public.spark_prefs set
    discover_on = case when p_patch ? 'discoverOn'
      then (p_patch ->> 'discoverOn')::boolean and private.spark_eligible(uid)
      else discover_on and private.spark_eligible(uid) end,
    intents = coalesce(v_intents, intents),
    year_pref = coalesce(p_patch ->> 'year', year_pref),
    scope = coalesce(p_patch ->> 'scope', scope),
    priority = coalesce(p_patch ->> 'priority', priority),
    paused_until = case when p_patch ? 'pausedUntil' then v_until else paused_until end,
    updated_at = now()
  where user_id = uid;
  return public.spark_prefs_get();
end $$;

-- Verified 18+ students on the caller's campus who are on, not paused, not blocked, with this intent.
-- Nobody is ranked: the order is a per-day shuffle, with shared clubs first only if the caller asked for that.
create function public.spark_deck(p_intent text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); me public.spark_prefs; my_year int; out_ jsonb;
begin
  select * into me from public.spark_prefs where user_id = uid;
  if not found or not private.has_discover(uid) or coalesce(me.paused_until > now(), false) then return '[]'::jsonb; end if;
  select substring(year from '^[0-9]')::int into my_year from public.profiles where user_id = uid;

  with candidates as (
    select pr.user_id, pr.name, pr.year, pr.degree, pr.dept, pr.interests, sp.intents, sp.looking_for, sp.seed
    from public.spark_prefs sp
    join public.profiles pr on pr.user_id = sp.user_id
    where sp.discover_on and p_intent = any (sp.intents) and sp.user_id <> uid
      and pr.campus_id = private.my_campus()
      and not exists (select 1 from public.spark_actions a where a.user_id = uid and a.target_id = sp.user_id)
      and private.spark_reachable(uid, sp.user_id)
      and (me.year_pref = 'any' or my_year is null
        or abs(substring(pr.year from '^[0-9]')::int - my_year) <= case when me.year_pref = 'same' then 0 else 1 end)
  ), cards as (
    select c.*,
      array(select cl.name from public.club_members a
            join public.club_members b on b.club_id = a.club_id and b.user_id = c.user_id and b.state = 'joined'
            join public.clubs cl on cl.id = a.club_id
            where a.user_id = uid and a.state = 'joined' order by cl.name limit 3) as clubs,
      array(select i from unnest(c.interests) i
            where i = any (select unnest(interests) from public.profiles where user_id = uid) order by i limit 3) as shared,
      (select count(*) from public.spark_actions x
       where x.user_id = uid and x.kind = 'connect'
         and private.connected(uid, x.target_id) and private.connected(c.user_id, x.target_id)) as mutuals
    from candidates c
  ), ordered as (
    select * from cards
    order by case when me.priority = 'clubs' and cardinality(clubs) > 0 then 0 else 1 end,
             md5(uid::text || user_id::text || (now() at time zone 'Asia/Kolkata')::date::text)
    limit 30
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', user_id, 'name', name, 'initials', private.disc_initials(name), 'year', private.disc_year_label(year),
    'branch', degree || ' · ' || dept,
    'prompt', coalesce(nullif(looking_for, ''), array_to_string(array(
        select case i when 'Friends' then 'new friends' when 'Study' then 'study partners' when 'Sports' then 'people to play with'
                      when 'Events' then 'a squad for events' else 'people to hang out with' end
        from unnest(intents) i), ', ')),
    'common', to_jsonb(clubs || shared || case when mutuals >= 2 then array[mutuals || ' mutuals'] else '{}'::text[] end),
    'tint', private.disc_tint_for(user_id), 'intent', p_intent, 'seed', seed
  ) order by case when me.priority = 'clubs' and cardinality(clubs) > 0 then 0 else 1 end,
             md5(uid::text || user_id::text || (now() at time zone 'Asia/Kolkata')::date::text)), '[]'::jsonb)
  into out_ from ordered;
  return out_;
end $$;

-- Silent. The card does not come back. Passing never removes an existing connection.
create function public.spark_pass(p_id text) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  insert into public.spark_actions (user_id, target_id, kind)
  select uid, u.id, 'pass' from public.users u where u.id::text = p_id and u.id <> uid and u.campus_id = private.my_campus()
  on conflict do nothing;
end $$;

-- A connect request. It becomes a connection only when the other person connects too. They are not told.
create function public.spark_connect(p_id text) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); other uuid;
begin
  if not private.has_discover(uid) then raise exception 'Discover is off' using errcode = 'P0001'; end if;
  perform private.require_poster();
  select id into other from public.users where id::text = p_id;
  if other is null or not private.spark_reachable(uid, other) then raise exception 'Not found' using errcode = 'P0001'; end if;
  insert into public.spark_actions (user_id, target_id, kind) values (uid, other, 'connect')
  on conflict (user_id, target_id) do update set kind = 'connect';
end $$;

-- ---------------------------------------------------------------------------
-- Shoot your shot
-- ---------------------------------------------------------------------------
create function private.invites_left(p_uid uuid) returns integer
language sql stable security definer set search_path = '' as $$
  select greatest(0, 3 - (select count(*)::integer from public.spark_invites
    where from_id = p_uid and (sent_at at time zone 'Asia/Kolkata')::date = (now() at time zone 'Asia/Kolkata')::date))
$$;

create function public.spark_invite_quota() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return jsonb_build_object('left', private.invites_left(uid), 'limit', 3,
    'resetsAt', private.disc_epoch_ms((((now() at time zone 'Asia/Kolkata')::date + 1)::timestamp) at time zone 'Asia/Kolkata'));
end $$;

create function public.spark_invite_spots() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); out_ jsonb;
begin
  select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name,
           'meta', concat_ws(' · ', x.dist, nullif(lower(x.busy_label), ''))) order by x.far, x.name), '[]'::jsonb)
  into out_
  from (
    select s.id, s.name, s.busy_label, private.disc_distance_text(s) as dist,
           case when s.on_campus then 0 else private.disc_metres(c.lat, c.lng, s.lat, s.lng) end as far
    from public.spots s cross join lateral private.disc_campus_center(s.campus_id) c
    where s.active and s.campus_id = private.my_campus()
    order by far, s.name limit 6
  ) x;
  return out_;
end $$;

-- A concrete plan: what, a public spot from Radar, and when. 3 a day, resetting at midnight India time.
create function public.spark_send_invite(p_to text, p_plan text, p_spot text, p_time text, p_message text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); other uuid; sp public.spots; exp_ timestamptz;
  v_plan text := btrim(coalesce(p_plan, '')); v_spot text := btrim(coalesce(p_spot, ''));
  v_time text := btrim(coalesce(p_time, '')); v_msg text := nullif(btrim(coalesce(p_message, '')), '');
begin
  if not private.has_discover(uid) then return jsonb_build_object('ok', false, 'reason', 'off'); end if;
  perform private.require_poster();
  if v_plan = '' or v_spot = '' or v_time = '' or char_length(v_plan) > 60 or char_length(v_time) > 40 then
    return jsonb_build_object('ok', false, 'reason', 'not_concrete');
  end if;
  select * into sp from public.spots where active and campus_id = private.my_campus() and name = v_spot limit 1;
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_concrete'); end if;
  if char_length(v_msg) > 140 then raise exception 'message_too_long' using errcode = 'P0001'; end if;
  -- Blocked, off, paused and unknown people all look the same.
  select id into other from public.users where id::text = p_to;
  if other is null or not private.spark_reachable(uid, other) then raise exception 'Not found' using errcode = 'P0001'; end if;
  perform pg_advisory_xact_lock(hashtextextended('spark-invite:' || uid::text, 0));
  if private.invites_left(uid) = 0 then return jsonb_build_object('ok', false, 'reason', 'limit'); end if;
  insert into public.spark_invites (from_id, to_id, plan, spot_id, spot_name, when_text, message)
  values (uid, other, v_plan, sp.id, sp.name, v_time, v_msg) returning expires_at into exp_;
  return jsonb_build_object('ok', true, 'left', private.invites_left(uid), 'expiresAt', private.disc_epoch_ms(exp_));
end $$;

-- Received and sent. A decline is indistinguishable from "no answer" on the sender's side.
create function public.spark_invites_list() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); rec jsonb; snt jsonb;
begin
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', i.id, 'fromId', i.from_id, 'fromName', p.name, 'initials', private.disc_initials(p.name), 'tint', private.disc_tint_for(i.from_id),
      'meta', concat_ws(' · ', nullif(concat_ws(' ', private.disc_year_label(p.year), p.dept), ''), sp.intents[1]),
      'plan', i.plan, 'when', i.when_text, 'where', concat_ws(' · ', i.spot_name, private.disc_distance_text(s)), 'message', i.message,
      'expiresAt', private.disc_epoch_ms(i.expires_at),
      'hoursLeft', greatest(0, ceil(extract(epoch from i.expires_at - now()) / 3600))::int,
      'replyKind', i.reply_kind, 'suggestedTime', i.suggested_time, 'seed', i.seed
    ) order by i.sent_at desc), '[]'::jsonb)
  into rec
  from public.spark_invites i
  join public.profiles p on p.user_id = i.from_id
  left join public.spark_prefs sp on sp.user_id = i.from_id
  left join public.spots s on s.id = i.spot_id
  where i.to_id = uid and not private.blocked_between(uid, i.from_id)
    and (i.expires_at > now() or (i.reply_kind is not null and i.sent_at > now() - interval '30 days'));

  select coalesce(jsonb_agg(jsonb_build_object(
      'id', i.id, 'toName', coalesce(p.name, 'Student'), 'initials', private.disc_initials(p.name), 'tint', private.disc_tint_for(i.to_id),
      'plan', i.plan, 'when', i.when_text,
      'status', case
          when i.reply_kind = 'accept' and not private.blocked_between(uid, i.to_id) then 'accepted'
          when i.reply_kind = 'suggest' and not private.blocked_between(uid, i.to_id) then 'suggested'
          when i.expires_at <= now() then 'expired'
          else 'sent' end,
      'suggestedTime', case when i.reply_kind = 'suggest' and not private.blocked_between(uid, i.to_id) then i.suggested_time end,
      'seed', i.seed
    ) order by i.sent_at desc), '[]'::jsonb)
  into snt
  from public.spark_invites i
  left join public.profiles p on p.user_id = i.to_id
  where i.from_id = uid and i.sent_at > now() - interval '30 days'
    -- People I blocked disappear. Someone blocking me changes nothing I can notice.
    and not exists (select 1 from public.blocks b where b.blocker_id = uid and b.blocked_id = i.to_id);
  return jsonb_build_object('received', rec, 'sent', snt);
end $$;

-- Receiver only. Accepting connects the two. A second reply changes nothing.
create function public.spark_respond_invite(p_id text, p_reply text, p_suggested_time text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); i public.spark_invites; v_time text := nullif(btrim(coalesce(p_suggested_time, '')), '');
begin
  select * into i from public.spark_invites where id::text = p_id and to_id = uid for update;
  if not found or private.blocked_between(uid, i.from_id) then raise exception 'Not found' using errcode = 'P0001'; end if;
  if i.reply_kind is not null then return; end if;
  if p_reply is null or p_reply not in ('accept', 'suggest', 'decline') then raise exception 'invalid_reply' using errcode = 'P0001'; end if;
  if i.expires_at <= now() then raise exception 'invite_expired' using errcode = 'P0001'; end if;
  if p_reply <> 'decline' then perform private.require_poster(); end if;
  if p_reply = 'suggest' and (v_time is null or char_length(v_time) > 40) then raise exception 'time_required' using errcode = 'P0001'; end if;
  update public.spark_invites set reply_kind = p_reply, suggested_time = case when p_reply = 'suggest' then v_time end, replied_at = now()
  where id = i.id;
  if p_reply = 'accept' then
    insert into public.spark_actions (user_id, target_id, kind) values (uid, i.from_id, 'connect'), (i.from_id, uid, 'connect')
    on conflict (user_id, target_id) do update set kind = 'connect';
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Radar: places and meetups. Never a person's position except the caller's own.
-- ---------------------------------------------------------------------------
create function public.radar_map(p_category text default 'All') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); cid uuid := private.my_campus(); c record; pins jsonb; ms jsonb; you jsonb;
  cat text := coalesce(p_category, 'All');
begin
  select * into c from private.disc_campus_center(cid);
  ms := private.live_meetups(uid);
  select coalesce(jsonb_agg(x.pin order by x.ord, x.name), '[]'::jsonb) into pins from (
    select 0 as ord, s.name, jsonb_build_object('id', s.id, 'category', s.category, 'name', split_part(s.name, ',', 1),
             'lat', s.lat, 'lng', s.lng, 'tint', s.tint, 'kind', 'spot', 'seed', s.seed) as pin
    from public.spots s where s.active and s.campus_id = cid and (cat = 'All' or s.category = cat)
    union all
    select 1, m ->> 'title', jsonb_build_object('id', m ->> 'id', 'category', 'Meetups', 'name', (m ->> 'title') || ' · ' || (m ->> 'going'),
             'lat', (m ->> 'lat')::float8 + 0.0004, 'lng', (m ->> 'lng')::float8 + 0.0004, 'tint', '#D4FF3A', 'kind', 'meetup', 'seed', m -> 'seed')
    from jsonb_array_elements(ms) m where cat in ('All', 'Meetups')
  ) x;
  select jsonb_build_object('lat', s.lat, 'lng', s.lng) into you from public.location_shares s
  where s.owner_id = uid and s.expires_at > now()
    and not coalesce((select ghost from public.location_prefs where user_id = uid), true);
  return jsonb_build_object('center', jsonb_build_object('lat', coalesce(c.lat, 0), 'lng', coalesce(c.lng, 0)),
    'pins', pins, 'meetups', ms, 'you', you, 'now', private.disc_epoch_ms(now()));
end $$;

-- "Here now" is null: Bunk3d does not track where students are, and never shows an invented count.
create function public.spot_detail(p_id text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); s public.spots := private.my_spot(p_id); tags jsonb;
begin
  select coalesce(jsonb_agg(jsonb_build_object('label', t.label,
      'votes', (select count(*) from public.spot_tag_votes v where v.spot_id = t.spot_id and v.label = t.label),
      'mine', exists (select 1 from public.spot_tag_votes v where v.spot_id = t.spot_id and v.label = t.label and v.user_id = uid))
      order by t.position, t.label), '[]'::jsonb)
  into tags from public.spot_tags t where t.spot_id = s.id;
  return jsonb_build_object('id', s.id, 'name', s.name, 'category', s.cat_label,
    'meta', concat_ws(' · ', s.cat_label, private.disc_distance_text(s), nullif(s.hours, ''), s.price_band),
    'priceBand', s.price_band, 'hereNow', null, 'busyLabel', s.busy_label, 'busyNote', s.busy_note, 'dealTitle', s.deal_title,
    'tags', tags, 'saved', exists (select 1 from public.spot_saves where user_id = uid and spot_id = s.id),
    'meetups', private.live_meetups(uid, s.id), 'seed', s.seed, 'now', private.disc_epoch_ms(now()));
end $$;

create function public.save_spot(p_id text, p_saved boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); s public.spots := private.my_spot(p_id);
begin
  if p_saved then insert into public.spot_saves (user_id, spot_id) values (uid, s.id) on conflict do nothing;
  else delete from public.spot_saves where user_id = uid and spot_id = s.id; end if;
end $$;

-- One vote per student per tag. Only the spot's existing tags can be voted.
create function public.vote_spot_tag(p_id text, p_label text, p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_poster(); s public.spots := private.my_spot(p_id);
begin
  if not exists (select 1 from public.spot_tags where spot_id = s.id and label = p_label) then
    raise exception 'Not found' using errcode = 'P0001';
  end if;
  if p_on then insert into public.spot_tag_votes (spot_id, label, user_id) values (s.id, p_label, uid) on conflict do nothing;
  else delete from public.spot_tag_votes where spot_id = s.id and label = p_label and user_id = uid; end if;
end $$;

-- ---------------------------------------------------------------------------
-- Meetups
-- ---------------------------------------------------------------------------
create function public.create_meetup(
  p_title text, p_spot text, p_starts_at timestamptz, p_duration_hours integer, p_visibility text, p_max integer,
  p_exact_spot text default null, p_description text default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); s public.spots; v_id uuid;
begin
  if not private.has_discover(uid) then raise exception 'Discover is off' using errcode = 'P0001'; end if;
  perform private.require_poster();
  s := private.my_spot(p_spot);
  if p_visibility is null or p_visibility not in ('campus', 'clubs', 'close') then raise exception 'invalid_visibility' using errcode = 'P0001'; end if;
  if p_starts_at is null or p_duration_hours is null or p_duration_hours not between 1 and 12
     or p_starts_at + make_interval(hours => p_duration_hours) <= now() or p_starts_at > now() + interval '60 days' then
    raise exception 'invalid_time' using errcode = 'P0001';
  end if;
  insert into public.meetups (campus_id, host_id, spot_id, title, description, exact_spot, starts_at, duration_hours, visibility, max_people)
  values (s.campus_id, uid, s.id, left(coalesce(nullif(btrim(p_title), ''), 'Meetup'), 60), nullif(left(btrim(coalesce(p_description, '')), 300), ''),
          left(coalesce(nullif(btrim(p_exact_spot), ''), s.name), 120), p_starts_at, p_duration_hours, p_visibility,
          least(30, greatest(2, coalesce(p_max, 8))))
  returning id into v_id;
  return v_id;
end $$;

-- exactSpot is present only for the host, and for approved people from 1 hour before the start.
create function public.meetup_detail(p_id text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); m public.meetups; s public.spots; st text; is_host boolean; join_ text; who text; initials_ jsonb; out_ jsonb;
begin
  select * into m from public.meetups where id::text = p_id;
  if not found or not private.can_see_meetup(m.id, uid) then raise exception 'Not found' using errcode = 'P0001'; end if;
  select * into s from public.spots where id = m.spot_id;
  is_host := m.host_id = uid;
  select state into st from public.meetup_members where meetup_id = m.id and user_id = uid;
  -- A declined request keeps looking pending: declines are silent.
  join_ := case when is_host or st = 'approved' then 'approved' when st is null then 'none' else 'pending' end;
  who := case m.visibility
    when 'campus' then (select regexp_replace(name, '\s+(University|College)$', '') from public.campuses where id = m.campus_id) || ' students · approval'
    when 'clubs' then 'My clubs only' else 'Close connections' end;
  select coalesce(jsonb_agg(jsonb_build_object('initials', private.disc_initials(x.name), 'tint', private.disc_tint_for(x.user_id)) order by x.decided_at), '[]'::jsonb)
  into initials_ from (
    select mm.user_id, p.name, mm.decided_at from public.meetup_members mm join public.profiles p on p.user_id = mm.user_id
    where mm.meetup_id = m.id and mm.state = 'approved' and mm.user_id <> m.host_id and not private.blocked_between(uid, mm.user_id)
    order by mm.decided_at limit 5
  ) x;
  out_ := jsonb_build_object('id', m.id, 'title', m.title, 'description', m.description,
    'hostName', coalesce((select name from public.profiles where user_id = m.host_id), 'Student'), 'isHost', is_host,
    'startsAt', private.disc_epoch_ms(m.starts_at), 'durationHours', m.duration_hours, 'area', s.name,
    'revealsAt', private.disc_epoch_ms(m.starts_at - interval '1 hour'), 'who', who, 'going', private.meetup_going(m.id),
    'max', m.max_people, 'goingInitials', initials_, 'joinState', join_, 'chatOpen', join_ = 'approved',
    'seed', m.seed, 'now', private.disc_epoch_ms(now()));
  if is_host or (st = 'approved' and now() >= m.starts_at - interval '1 hour' and private.restriction(uid) not in ('banned', 'removed')) then
    out_ := out_ || jsonb_build_object('exactSpot', m.exact_spot);
  end if;
  return out_;
end $$;

create function public.request_join_meetup(p_id text) returns text
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_poster(); m public.meetups; st text;
begin
  select * into m from public.meetups where id::text = p_id;
  if not found or not private.can_see_meetup(m.id, uid) then raise exception 'Not found' using errcode = 'P0001'; end if;
  if m.host_id = uid then return 'approved'; end if;
  if not private.spark_eligible(uid) then raise exception 'verify_required' using errcode = 'P0001'; end if;
  select state into st from public.meetup_members where meetup_id = m.id and user_id = uid;
  if st is null then
    if m.starts_at + make_interval(hours => m.duration_hours) <= now() then raise exception 'meetup_ended' using errcode = 'P0001'; end if;
    insert into public.meetup_members (meetup_id, user_id) values (m.id, uid) on conflict do nothing;
    return 'pending';
  end if;
  return case when st = 'approved' then 'approved' else 'pending' end;
end $$;

-- Host only: who is waiting.
create function public.meetup_join_requests(p_id text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); m public.meetups; out_ jsonb;
begin
  select * into m from public.meetups where id::text = p_id and host_id = uid;
  if not found then raise exception 'Not found' using errcode = 'P0001'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('userId', mm.user_id, 'name', p.name, 'initials', private.disc_initials(p.name),
      'tint', private.disc_tint_for(mm.user_id), 'requestedAt', private.disc_epoch_ms(mm.requested_at)) order by mm.requested_at), '[]'::jsonb)
  into out_ from public.meetup_members mm join public.profiles p on p.user_id = mm.user_id
  where mm.meetup_id = m.id and mm.state = 'pending' and not private.blocked_between(uid, mm.user_id);
  return out_;
end $$;

-- Host only: approve or decline (also removes an approved person).
create function public.decide_meetup_join(p_id text, p_user uuid, p_approve boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); m public.meetups; st text;
begin
  select * into m from public.meetups where id::text = p_id and host_id = uid for update;
  if not found then raise exception 'Not found' using errcode = 'P0001'; end if;
  select state into st from public.meetup_members where meetup_id = m.id and user_id = p_user;
  if st is null then raise exception 'Not found' using errcode = 'P0001'; end if;
  if p_approve then
    if private.blocked_between(uid, p_user) then raise exception 'Not found' using errcode = 'P0001'; end if;
    if st <> 'approved' and private.meetup_going(m.id) >= m.max_people then raise exception 'meetup_full' using errcode = 'P0001'; end if;
  end if;
  update public.meetup_members set state = case when p_approve then 'approved' else 'declined' end, decided_at = now()
  where meetup_id = m.id and user_id = p_user;
end $$;

-- ---------------------------------------------------------------------------
-- Location sharing
-- ---------------------------------------------------------------------------
create function private.location_state(p_uid uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  with s as (select * from public.location_shares where owner_id = p_uid and expires_at > now()),
  v as (
    select x.viewer_id, split_part(coalesce(p.name, 'Student'), ' ', 1) as first
    from s join public.location_share_viewers x on x.owner_id = s.owner_id
    left join public.profiles p on p.user_id = x.viewer_id
    where not private.blocked_between(p_uid, x.viewer_id)
  )
  select jsonb_build_object(
    'ghost', coalesce((select ghost from public.location_prefs where user_id = p_uid), true),
    'active', (select jsonb_build_object(
        'personIds', coalesce((select jsonb_agg(viewer_id order by first, viewer_id) from v), '[]'::jsonb),
        'names', coalesce((select jsonb_agg(first order by first, viewer_id) from v), '[]'::jsonb),
        'expiresAt', private.disc_epoch_ms(s.expires_at),
        'minutesLeft', greatest(0, ceil(extract(epoch from s.expires_at - now()) / 60))::int) from s),
    'approx', (select jsonb_build_object('lat', s.lat, 'lng', s.lng) from s))
$$;

create function public.location_sharing() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  delete from public.location_shares where owner_id = uid and expires_at <= now();
  return private.location_state(uid);
end $$;

-- Connections only, never anyone blocked either way.
create function public.share_targets() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); out_ jsonb;
begin
  select coalesce(jsonb_agg(jsonb_build_object('id', p.user_id, 'name', p.name, 'initials', private.disc_initials(p.name),
      'tint', private.disc_tint_for(p.user_id)) order by p.name, p.user_id), '[]'::jsonb)
  into out_ from public.spark_actions a join public.profiles p on p.user_id = a.target_id
  where a.user_id = uid and a.kind = 'connect' and private.connected(uid, a.target_id)
    and private.restriction(a.target_id) not in ('banned', 'removed');
  return out_;
end $$;

create function public.set_ghost(p_on boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  insert into public.location_prefs (user_id, ghost) values (uid, coalesce(p_on, true))
  on conflict (user_id) do update set ghost = excluded.ghost;
  return private.location_state(uid);
end $$;

-- p_lat/p_lng are the device position. They are snapped here, before anything is written, and then forgotten.
create function public.start_location_share(p_person_ids text[], p_minutes integer, p_lat double precision, p_lng double precision) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); viewers uuid[]; v_lat double precision;
begin
  if p_minutes is null or p_minutes not in (15, 30, 60) then return jsonb_build_object('ok', false, 'reason', 'bad_duration'); end if;
  select coalesce(array_agg(u.id), '{}') into viewers from public.users u
  where u.id::text = any (coalesce(p_person_ids, '{}')) and u.id <> uid and private.connected(uid, u.id)
    and private.restriction(u.id) not in ('banned', 'removed');
  if cardinality(viewers) = 0 then return jsonb_build_object('ok', false, 'reason', 'nobody'); end if;
  if not private.is_verified() then raise exception 'verify_required' using errcode = 'P0001'; end if;
  if p_lat is null or p_lng is null or not (p_lat between -90 and 90) or not (p_lng between -180 and 180) then
    raise exception 'position_required' using errcode = 'P0001';
  end if;
  v_lat := private.snap_lat(p_lat);
  delete from public.location_shares where owner_id = uid;
  insert into public.location_shares (owner_id, lat, lng, expires_at)
  values (uid, v_lat, private.snap_lng(p_lat, p_lng), now() + make_interval(mins => p_minutes));
  insert into public.location_share_viewers (owner_id, viewer_id) select uid, x from unnest(viewers) x;
  return jsonb_build_object('ok', true, 'state', private.location_state(uid));
end $$;

-- Add 15 minutes, never beyond an hour from now. A share that has ended stays ended.
create function public.extend_location_share() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  update public.location_shares set expires_at = least(now() + interval '60 minutes', expires_at + interval '15 minutes')
  where owner_id = uid and expires_at > now();
  return private.location_state(uid);
end $$;

create function public.stop_location_share() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  delete from public.location_shares where owner_id = uid;
  return private.location_state(uid);
end $$;

-- What others are sharing with the caller right now.
create function public.locations_shared_with_me() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); out_ jsonb;
begin
  select coalesce(jsonb_agg(jsonb_build_object('ownerId', s.owner_id, 'name', coalesce(p.name, 'Student'),
      'initials', private.disc_initials(p.name), 'tint', private.disc_tint_for(s.owner_id), 'lat', s.lat, 'lng', s.lng,
      'expiresAt', private.disc_epoch_ms(s.expires_at),
      'minutesLeft', greatest(0, ceil(extract(epoch from s.expires_at - now()) / 60))::int) order by s.expires_at), '[]'::jsonb)
  into out_ from public.location_shares s left join public.profiles p on p.user_id = s.owner_id
  where s.owner_id <> uid and private.sees_location(s.owner_id);
  return out_;
end $$;

-- For a scheduled job: delete finished shares. Reads are already correct without it.
create function public.purge_expired_location_shares() returns integer
language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  delete from public.location_shares where expires_at <= now();
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------
grant execute on function private.sees_location(uuid) to authenticated;
grant execute on function
  public.spark_prefs_get(), public.spark_prefs_update(jsonb), public.spark_deck(text), public.spark_pass(text), public.spark_connect(text),
  public.spark_invite_quota(), public.spark_invite_spots(), public.spark_send_invite(text, text, text, text, text),
  public.spark_invites_list(), public.spark_respond_invite(text, text, text),
  public.radar_map(text), public.spot_detail(text), public.save_spot(text, boolean), public.vote_spot_tag(text, text, boolean),
  public.create_meetup(text, text, timestamptz, integer, text, integer, text, text), public.meetup_detail(text),
  public.request_join_meetup(text), public.meetup_join_requests(text), public.decide_meetup_join(text, uuid, boolean),
  public.location_sharing(), public.share_targets(), public.set_ghost(boolean),
  public.start_location_share(text[], integer, double precision, double precision),
  public.extend_location_share(), public.stop_location_share(), public.locations_shared_with_me()
to authenticated;
