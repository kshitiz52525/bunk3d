-- Poppin' (HANDOFF section 4): events, RSVP and waitlist, teams, tickets with a rotating HMAC QR, check-in,
-- results and certificates, paid tickets and refunds. All money is integer paise computed here.
-- Capacity is protected by locking the event row (`for update`) before any seat is taken or freed.

create table public.events (
  id uuid primary key default gen_random_uuid(),
  campus_id uuid not null references public.campuses (id) on delete cascade,
  host_club_id uuid references public.clubs (id) on delete set null,
  host_name text not null,
  host_verified boolean not null default true,
  title text not null check (char_length(title) between 3 and 120),
  category text not null check (category in ('Tech', 'Cultural', 'Sports', 'Workshop', 'Fest')),
  description text not null default '' check (char_length(description) <= 4000),
  rules text not null default '' check (char_length(rules) <= 2000),
  venue text not null check (char_length(venue) between 1 and 160),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  doors_at timestamptz not null,
  rsvp_by timestamptz not null,
  capacity integer check (capacity >= 1),
  price_paise bigint check (price_paise > 0), -- null = free
  team_event boolean not null default false,
  tint text not null default 'lime' check (tint in ('lime', 'violet', 'sky', 'pink', 'grey')),
  cancelled_at timestamptz,
  results_published_at timestamptz,
  results_of_teams integer,
  certificate_title text,
  signed_by text,
  created_by uuid references auth.users (id) on delete set null, -- not granted to clients
  seed boolean not null default false,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);
create index events_campus_idx on public.events (campus_id, starts_at);

create table public.tickets (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  team_id uuid,
  status text not null default 'valid' check (status in ('valid', 'used', 'cancelled', 'refunded')),
  paid_paise bigint,
  checked_in_at timestamptz,
  issued_at timestamptz not null default now(),
  unique (event_id, user_id)
);
create index tickets_user_idx on public.tickets (user_id);
-- The QR key lives apart from the ticket row. Only functions read it: for the holder, and for staff at the door.
create table private.ticket_secrets (
  ticket_id uuid primary key references public.tickets (id) on delete cascade,
  secret text not null
);
create table public.checkins (
  ticket_id uuid primary key references public.tickets (id) on delete cascade,
  event_id uuid not null references public.events (id) on delete cascade,
  scanned_at timestamptz not null,
  scanned_by uuid references auth.users (id) on delete set null,
  synced_at timestamptz not null default now()
);

create table public.event_waitlist (
  event_id uuid not null references public.events (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  joined_at timestamptz not null default clock_timestamp(),
  offered_at timestamptz,
  hold_until timestamptz,
  primary key (event_id, user_id)
);
create table public.seat_holds (
  event_id uuid not null references public.events (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  expires_at timestamptz not null,
  primary key (event_id, user_id)
);

create table public.ticket_payments (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events (id) on delete cascade,
  user_id uuid references public.users (id) on delete set null,
  method text not null check (method in ('upi', 'card', 'netbanking')),
  subtotal_paise bigint not null,
  platform_fee_paise bigint not null,
  gst_paise bigint not null,
  total_paise bigint not null,
  status text not null default 'created' check (status in ('created', 'paid', 'failed', 'refund_due', 'refunded')),
  provider text not null default 'razorpay',
  provider_ref text unique,
  ticket_id uuid, -- no foreign key: the payment record outlives the ticket row
  refund_paise bigint,
  refund_ref text,
  created_at timestamptz not null default now(),
  paid_at timestamptz,
  refunded_at timestamptz
);
create index ticket_payments_user_idx on public.ticket_payments (user_id, event_id);
create unique index ticket_payments_one_open on public.ticket_payments (user_id, event_id) where status = 'created';

create table public.teams (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events (id) on delete cascade,
  name text not null check (char_length(name) between 2 and 30),
  code text not null unique,
  captain_id uuid not null references public.users (id) on delete cascade,
  registered_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.team_members (
  team_id uuid not null references public.teams (id) on delete cascade,
  event_id uuid not null references public.events (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  status text not null check (status in ('captain', 'accepted', 'invited')),
  invited_at timestamptz not null default clock_timestamp(),
  primary key (team_id, user_id)
);
-- One team per student per event (an invitation does not count until it is accepted).
create unique index team_members_one_per_event on public.team_members (event_id, user_id) where status <> 'invited';

create table public.event_placements (
  event_id uuid not null references public.events (id) on delete cascade,
  position smallint not null,
  place smallint not null check (place >= 1),
  team_name text not null,
  members_label text not null default '',
  project text,
  ticket_ids uuid[] not null default '{}', -- not granted to clients
  primary key (event_id, position)
);
create table public.certificates (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  title text not null,
  issued_by text not null,
  verify_code text not null unique,
  issued_at timestamptz not null default now(),
  seed boolean not null default false,
  unique (event_id, user_id)
);
create index certificates_user_idx on public.certificates (user_id);
create table public.event_ratings (
  event_id uuid not null references public.events (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  stars smallint not null check (stars between 1 and 5),
  primary key (event_id, user_id)
);

-- ---------------------------------------------------------------------------
-- Row level security
-- ---------------------------------------------------------------------------
create function private.poppin_event_on_my_campus(p_event uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.events where id = p_event and campus_id = private.my_campus())
$$;
create function private.poppin_in_team(p_team uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.team_members where team_id = p_team and user_id = (select auth.uid()) and status <> 'invited')
$$;

alter table public.events enable row level security;
create policy events_read_campus on public.events for select to authenticated using (campus_id = private.my_campus());
grant select (id, campus_id, host_club_id, host_name, host_verified, title, category, description, rules, venue, starts_at, ends_at, doors_at,
  rsvp_by, capacity, price_paise, team_event, tint, cancelled_at, results_published_at, results_of_teams, certificate_title, signed_by, seed, created_at)
  on public.events to authenticated;

alter table public.tickets enable row level security;
create policy tickets_read_own on public.tickets for select to authenticated using (user_id = (select auth.uid()));
grant select on public.tickets to authenticated;
alter table public.checkins enable row level security; -- no policies, no grants: staff go through functions
alter table public.event_waitlist enable row level security;
create policy event_waitlist_read_own on public.event_waitlist for select to authenticated using (user_id = (select auth.uid()));
grant select on public.event_waitlist to authenticated;
alter table public.seat_holds enable row level security;
create policy seat_holds_read_own on public.seat_holds for select to authenticated using (user_id = (select auth.uid()));
grant select on public.seat_holds to authenticated;
alter table public.ticket_payments enable row level security;
create policy ticket_payments_read_own on public.ticket_payments for select to authenticated using (user_id = (select auth.uid()));
grant select on public.ticket_payments to authenticated;
alter table public.teams enable row level security;
create policy teams_read_member on public.teams for select to authenticated using (private.poppin_in_team(id));
grant select on public.teams to authenticated;
alter table public.team_members enable row level security;
create policy team_members_read on public.team_members for select to authenticated using (user_id = (select auth.uid()) or private.poppin_in_team(team_id));
grant select on public.team_members to authenticated;
alter table public.event_placements enable row level security;
create policy event_placements_read on public.event_placements for select to authenticated using (private.poppin_event_on_my_campus(event_id));
grant select (event_id, position, place, team_name, members_label, project) on public.event_placements to authenticated;
alter table public.certificates enable row level security;
create policy certificates_read_own on public.certificates for select to authenticated using (user_id = (select auth.uid()));
grant select on public.certificates to authenticated;
alter table public.event_ratings enable row level security;
create policy event_ratings_read_own on public.event_ratings for select to authenticated using (user_id = (select auth.uid()));
grant select on public.event_ratings to authenticated;

-- ---------------------------------------------------------------------------
-- Small helpers
-- ---------------------------------------------------------------------------
create function private.poppin_ms(t timestamptz) returns bigint
language sql immutable set search_path = '' as $$ select floor(extract(epoch from t) * 1000)::bigint $$;
create function private.poppin_at(ms bigint) returns timestamptz
language sql immutable set search_path = '' as $$ select to_timestamp(ms / 1000.0) $$;
create function private.poppin_when(p_starts timestamptz, p_ends timestamptz) returns text
language sql stable set search_path = '' as $$
  select case when p_ends < now() then 'past' when p_starts < now() + interval '7 days' then 'week' else 'upcoming' end
$$;
create function private.poppin_initials(p_name text) returns text
language sql immutable set search_path = '' as $$
  select coalesce(upper(left(string_agg(left(w, 1), '' order by i), 2)), '')
  from regexp_split_to_table(btrim(regexp_replace(coalesce(p_name, ''), '[^a-zA-Z ]', ' ', 'g')), '\s+') with ordinality as x(w, i) where w <> ''
$$;
create function private.poppin_name(p_user uuid) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce((select name from public.profiles where user_id = p_user), 'Student')
$$;
-- "Full refund until 48h before the event, none after; automatic refund if the host cancels."
create function private.poppin_refund_paise(p_total bigint, p_starts timestamptz, p_now timestamptz, p_host_cancelled boolean) returns bigint
language sql immutable set search_path = '' as $$
  select case when p_host_cancelled or p_starts - p_now >= interval '48 hours' then p_total else 0 end
$$;

-- Rotating QR: HMAC-SHA256(key = the ticket secret, message = "<ticketId>:<minute window>"), first 128 bits in hex.
-- Must stay identical to core `ticketQrPayload`.
create function private.poppin_qr_sig(p_secret text, p_ticket text, p_window bigint) returns text
language sql immutable set search_path = '' as $$
  select left(encode(extensions.hmac(convert_to(p_ticket || ':' || p_window::text, 'utf8'), convert_to(p_secret, 'utf8'), 'sha256'), 'hex'), 32)
$$;

-- A verified student who is the joined lead of the club.
create function private.poppin_leads(p_club uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.club_members m join public.users u on u.id = m.user_id
    where m.club_id = p_club and m.user_id = (select auth.uid()) and m.role = 'lead' and m.state = 'joined' and u.verified_status = 'verified')
$$;
-- Who may run the door and the console for an event: college staff of its campus, staff or student lead of the hosting club.
create function private.poppin_can_host(p_campus uuid, p_club uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.staff_members s where s.user_id = (select auth.uid()) and s.active
      and ((s.role = 'college_admin' and s.campus_id = p_campus) or (s.role in ('club_lead', 'club_coordinator') and p_club is not null and s.club_id = p_club)))
    or (p_club is not null and private.poppin_leads(p_club))
$$;
create function private.poppin_require_host(p_event uuid) returns public.events
language plpgsql security definer set search_path = '' as $$
declare e public.events;
begin
  if (select auth.uid()) is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into e from public.events where id = p_event for update;
  if not found then raise exception 'not_found' using errcode = 'P0001'; end if;
  if not private.poppin_can_host(e.campus_id, e.host_club_id) then raise exception 'forbidden' using errcode = '42501'; end if;
  return e;
end $$;

-- The event row, locked, if the signed-in student's campus has it.
create function private.poppin_my_event(p_event uuid) returns public.events
language plpgsql security definer set search_path = '' as $$
declare e public.events;
begin
  select * into e from public.events where id = p_event and campus_id = private.my_campus() for update;
  if not found then raise exception 'not_found' using errcode = 'P0001'; end if;
  return e;
end $$;

-- Seats in use: live tickets, checkout holds and waitlist offers. p_except leaves one student out.
create function private.poppin_taken(p_event uuid, p_except uuid) returns integer
language sql stable security definer set search_path = '' as $$
  select count(*)::integer from (
    select user_id from public.tickets where event_id = p_event and status in ('valid', 'used')
    union select user_id from public.seat_holds where event_id = p_event and expires_at > now()
    union select user_id from public.event_waitlist where event_id = p_event and hold_until > now()
  ) x where p_except is null or user_id <> p_except
$$;
create function private.poppin_has_room(e public.events, p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select e.capacity is null or private.poppin_taken(e.id, p_user) < e.capacity
$$;

-- Drop lapsed 2 hour holds and offer free seats to the longest waiting. Correct whenever it is called; a job may call it too.
-- The caller holds the event lock.
create function private.poppin_refresh_waitlist(p_event uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.events; next_user uuid;
begin
  select * into e from public.events where id = p_event;
  if not found or e.cancelled_at is not null or e.ends_at <= now() then return; end if;
  delete from public.event_waitlist where event_id = p_event and hold_until <= now();
  loop
    exit when e.capacity is not null and private.poppin_taken(p_event, null) >= e.capacity;
    select user_id into next_user from public.event_waitlist where event_id = p_event and offered_at is null order by joined_at, user_id limit 1;
    exit when next_user is null;
    update public.event_waitlist set offered_at = now(), hold_until = now() + interval '2 hours' where event_id = p_event and user_id = next_user;
  end loop;
end $$;

create function private.poppin_issue(p_event uuid, p_user uuid, p_team uuid, p_paid bigint) returns uuid
language plpgsql security definer set search_path = '' as $$
declare tid uuid;
begin
  select id into tid from public.tickets where event_id = p_event and user_id = p_user and status in ('valid', 'used');
  if tid is not null then
    if p_team is not null then update public.tickets set team_id = p_team where id = tid; end if;
  else
    delete from public.tickets where event_id = p_event and user_id = p_user;
    insert into public.tickets (event_id, user_id, team_id, paid_paise) values (p_event, p_user, p_team, p_paid) returning id into tid;
    insert into private.ticket_secrets (ticket_id, secret) values (tid, encode(extensions.gen_random_bytes(32), 'hex'));
  end if;
  delete from public.event_waitlist where event_id = p_event and user_id = p_user;
  delete from public.seat_holds where event_id = p_event and user_id = p_user;
  return tid;
end $$;

-- ---------------------------------------------------------------------------
-- Shapes returned to the app (contract field names)
-- ---------------------------------------------------------------------------
create function private.poppin_summary(e public.events) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); w public.event_waitlist; tk public.tickets; going integer; my text := 'none'; st text; wh text; place integer; pos integer;
begin
  select * into tk from public.tickets where event_id = e.id and user_id = uid;
  select * into w from public.event_waitlist where event_id = e.id and user_id = uid and (hold_until is null or hold_until > now());
  select count(*) into going from public.tickets where event_id = e.id and status in ('valid', 'used');
  wh := private.poppin_when(e.starts_at, e.ends_at);
  st := case when e.cancelled_at is not null then 'cancelled' when wh = 'past' then 'ended' when not private.poppin_has_room(e, uid) then 'full' else 'open' end;
  if tk.status in ('valid', 'used') then my := 'going';
  elsif w.user_id is not null and w.hold_until is null then my := 'waitlist';
  elsif w.user_id is null and exists (select 1 from public.team_members m join public.teams t on t.id = m.team_id
      where m.event_id = e.id and m.user_id = uid and m.status <> 'invited' and t.registered_at is null) then my := 'team_pending';
  end if;
  -- A student who has been offered a freed seat sees the event as open to them ('none'), with the time it is held until.
  if my = 'waitlist' then
    select count(*) into pos from public.event_waitlist x where x.event_id = e.id and x.offered_at is null and (x.joined_at, x.user_id) <= (w.joined_at, w.user_id);
  end if;
  if tk.id is not null then
    select min(p.place) into place from public.event_placements p where p.event_id = e.id and tk.id = any (p.ticket_ids);
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
      'id', e.id, 'title', e.title, 'hostName', e.host_name, 'hostVerified', e.host_verified, 'category', e.category,
      'startsAt', private.poppin_ms(e.starts_at), 'endsAt', private.poppin_ms(e.ends_at), 'venue', e.venue, 'tint', e.tint,
      'ticketKind', case when e.price_paise is null then 'free' else 'paid' end, 'pricePaise', e.price_paise,
      'goingCount', going, 'friendsGoing', 0, 'when', wh, 'status', st, 'teamEvent', e.team_event,
      'resultsPublished', e.results_published_at is not null, 'my', my, 'myPlace', place, 'waitlistPosition', pos,
      'waitlistHoldUntil', private.poppin_ms(w.hold_until), 'seed', case when e.seed then true end))
    || jsonb_build_object('capacity', e.capacity);
end $$;

create function private.poppin_detail(e public.events) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare tk public.tickets; refund bigint;
begin
  select * into tk from public.tickets where event_id = e.id and user_id = (select auth.uid());
  if tk.status = 'valid' and tk.paid_paise is not null then
    refund := private.poppin_refund_paise(tk.paid_paise, e.starts_at, now(), e.cancelled_at is not null);
  end if;
  return private.poppin_summary(e) || jsonb_build_object(
      'hostClubId', e.host_club_id, 'description', e.description, 'rules', e.rules,
      'rsvpBy', private.poppin_ms(e.rsvp_by), 'doorsAt', private.poppin_ms(e.doors_at),
      'friendInitials', '[]'::jsonb, 'friendsLabel', '',
      'waitlistCount', (select count(*) from public.event_waitlist w where w.event_id = e.id and w.offered_at is null),
      'cancelledByHost', e.cancelled_at is not null)
    || jsonb_strip_nulls(jsonb_build_object('refundIfCancelledPaise', refund, 'myTicketId', tk.id));
end $$;

create function private.poppin_ticket_json(tk public.tickets) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', tk.id, 'eventId', e.id, 'eventTitle', e.title, 'hostName', e.host_name, 'startsAt', private.poppin_ms(e.starts_at),
    'doorsAt', private.poppin_ms(e.doors_at), 'venue', e.venue, 'holderName', private.poppin_name(tk.user_id),
    'teamName', (select name from public.teams where id = tk.team_id), 'tint', e.tint, 'status', tk.status, 'paidPaise', tk.paid_paise,
    'qrSecret', (select secret from private.ticket_secrets where ticket_id = tk.id), 'seed', case when e.seed then true end))
  from public.events e where e.id = tk.event_id
$$;

create function private.poppin_team_json(t public.teams) returns jsonb
language sql stable security definer set search_path = '' as $$
  with m as (
    select m.*, p.name, p.username from public.team_members m left join public.profiles p on p.user_id = m.user_id
    where m.team_id = t.id and (m.user_id = (select auth.uid()) or not private.blocked_between((select auth.uid()), m.user_id))
  )
  select jsonb_build_object('id', t.id, 'eventId', t.event_id, 'name', t.name, 'code', t.code,
    'captainIsMe', t.captain_id = (select auth.uid()),
    'members', (select jsonb_agg(jsonb_build_object('initials', private.poppin_initials(coalesce(m.name, m.username)), 'username', coalesce(m.username, ''),
        'name', coalesce(m.name, 'Student'), 'status', m.status, 'isMe', m.user_id = (select auth.uid())) order by m.status <> 'captain', m.invited_at, m.username) from m),
    'acceptedCount', (select count(*) from public.team_members x where x.team_id = t.id and x.status <> 'invited'),
    'minSize', 2, 'maxSize', 4,
    'ready', (select count(*) >= 2 from public.team_members x where x.team_id = t.id and x.status <> 'invited'),
    'registered', t.registered_at is not null)
$$;

-- ---------------------------------------------------------------------------
-- Student functions
-- ---------------------------------------------------------------------------
create function public.poppin_events(p_when text, p_category text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare eid uuid;
begin
  perform private.require_user();
  for eid in select e.id from public.events e where e.campus_id = private.my_campus()
      and exists (select 1 from public.event_waitlist w where w.event_id = e.id) order by e.id for update loop
    perform private.poppin_refresh_waitlist(eid);
  end loop;
  return coalesce((select jsonb_agg(private.poppin_summary(e)
      order by case when p_when = 'past' then -extract(epoch from e.starts_at) else extract(epoch from e.starts_at) end, e.id)
    from public.events e
    where e.campus_id = private.my_campus() and private.poppin_when(e.starts_at, e.ends_at) = p_when
      and (p_category is null or e.category = p_category)), '[]'::jsonb);
end $$;

create function public.poppin_event(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events;
begin
  perform private.require_user();
  select * into e from public.events where id = p_event and campus_id = private.my_campus() for update;
  if not found then return null; end if;
  perform private.poppin_refresh_waitlist(p_event);
  return private.poppin_detail(e);
end $$;

-- Pending-verification students may RSVP. Free events only; full events join the waitlist.
create function public.poppin_rsvp(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); e public.events := private.poppin_my_event(p_event); w public.event_waitlist; pos integer;
begin
  if e.cancelled_at is not null then return '{"ok": false, "reason": "cancelled"}'; end if;
  if e.ends_at < now() then return '{"ok": false, "reason": "ended"}'; end if;
  perform private.poppin_refresh_waitlist(p_event);
  if exists (select 1 from public.tickets where event_id = p_event and user_id = uid and status in ('valid', 'used')) then
    return '{"ok": false, "reason": "already"}';
  end if;
  select * into w from public.event_waitlist where event_id = p_event and user_id = uid;
  if w.user_id is not null and w.hold_until is null then return '{"ok": false, "reason": "already"}'; end if;
  if e.price_paise is not null then return '{"ok": false, "reason": "payment_required"}'; end if;
  if w.user_id is null and not private.poppin_has_room(e, uid) then
    insert into public.event_waitlist (event_id, user_id) values (p_event, uid) returning * into w;
    select count(*) into pos from public.event_waitlist x where x.event_id = p_event and x.offered_at is null and (x.joined_at, x.user_id) <= (w.joined_at, w.user_id);
    return jsonb_build_object('ok', true, 'status', 'waitlist', 'position', pos);
  end if;
  return jsonb_build_object('ok', true, 'status', 'going', 'ticketId', private.poppin_issue(p_event, uid, null, null));
end $$;

-- Leave the waitlist, a team, or give up a ticket. The refund is worked out here.
create function public.poppin_cancel_rsvp(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); e public.events := private.poppin_my_event(p_event); tk public.tickets; refund bigint := 0; m record; heir uuid;
begin
  delete from public.event_waitlist where event_id = p_event and user_id = uid;
  delete from public.seat_holds where event_id = p_event and user_id = uid;
  select * into tk from public.tickets where event_id = p_event and user_id = uid;
  if tk.status = 'used' then return jsonb_build_object('refundPaise', 0); end if;
  -- Leave any team for this event; a leaving captain hands over to the longest standing member.
  if e.ends_at >= now() then
    for m in delete from public.team_members where event_id = p_event and user_id = uid returning team_id, status loop
      if m.status = 'captain' then
        select user_id into heir from public.team_members where team_id = m.team_id and status = 'accepted' order by invited_at limit 1;
        if heir is null then delete from public.teams where id = m.team_id;
        else
          update public.team_members set status = 'captain' where team_id = m.team_id and user_id = heir;
          update public.teams set captain_id = heir where id = m.team_id;
        end if;
      end if;
    end loop;
  end if;
  if tk.status = 'valid' and e.ends_at >= now() then
    if tk.paid_paise is not null then
      refund := private.poppin_refund_paise(tk.paid_paise, e.starts_at, now(), e.cancelled_at is not null);
    end if;
    update public.tickets set status = case when refund > 0 then 'refunded' else 'cancelled' end, team_id = null where id = tk.id;
    if refund > 0 then
      update public.ticket_payments set status = 'refund_due', refund_paise = refund where ticket_id = tk.id and status = 'paid';
    end if;
  end if;
  perform private.poppin_refresh_waitlist(p_event);
  return jsonb_build_object('refundPaise', refund);
end $$;

create function public.poppin_ticket(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return (select private.poppin_ticket_json(t) from public.tickets t where t.event_id = p_event and t.user_id = uid);
end $$;

create function public.poppin_my_tickets() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return coalesce((select jsonb_agg(private.poppin_ticket_json(t) order by e.starts_at desc)
    from public.tickets t join public.events e on e.id = t.event_id where t.user_id = uid), '[]'::jsonb);
end $$;

create function public.poppin_my_certificates() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'eventId', c.event_id, 'eventTitle', e.title, 'title', c.title,
      'issuedBy', c.issued_by, 'verifyCode', c.verify_code, 'issuedAt', private.poppin_ms(c.issued_at))
      || case when c.seed then '{"seed": true}'::jsonb else '{}'::jsonb end order by c.issued_at desc)
    from public.certificates c join public.events e on e.id = c.event_id where c.user_id = uid), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------------------
-- Checkout. The client never says what to charge and can never mark a payment as paid.
-- ---------------------------------------------------------------------------
create function public.poppin_quote(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); e public.events; pr record; until_ timestamptz := now() + interval '10 minutes';
begin
  select * into e from public.events where id = p_event and campus_id = private.my_campus() for update;
  if not found or e.price_paise is null or e.cancelled_at is not null or e.ends_at < now() then return null; end if;
  if not exists (select 1 from public.tickets where event_id = p_event and user_id = uid and status in ('valid', 'used')) then
    if not private.poppin_has_room(e, uid) then return null; end if;
    insert into public.seat_holds (event_id, user_id, expires_at) values (p_event, uid, until_)
    on conflict (event_id, user_id) do update set expires_at = excluded.expires_at;
  end if;
  select * into pr from private.price_ticket(e.price_paise, 1);
  return jsonb_build_object('eventId', e.id, 'eventTitle', e.title, 'startsAt', private.poppin_ms(e.starts_at), 'venue', e.venue,
    'hostName', e.host_name, 'hostVerified', e.host_verified,
    'price', jsonb_build_object('pricePaise', e.price_paise, 'qty', 1, 'subtotalPaise', pr.subtotal_paise,
      'platformFeePaise', pr.platform_fee_paise, 'gstPaise', pr.gst_paise, 'totalPaise', pr.total_paise),
    'holdExpiresAt', private.poppin_ms(until_));
end $$;

-- Opens (or reuses) the one pending payment for this student and event. Confirmation is service_role only.
create function public.poppin_create_order(p_event uuid, p_method text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); e public.events := private.poppin_my_event(p_event); tk public.tickets; pr record; pid uuid;
begin
  if p_method is null or p_method not in ('upi', 'card', 'netbanking') then raise exception 'invalid' using errcode = 'P0001'; end if;
  if e.price_paise is null then raise exception 'not_found' using errcode = 'P0001'; end if;
  select * into tk from public.tickets where event_id = p_event and user_id = uid and status in ('valid', 'used');
  if tk.id is not null then
    return jsonb_build_object('ok', true, 'paid', true, 'ticketId', tk.id, 'paidPaise', coalesce(tk.paid_paise, 0),
      'paymentRef', coalesce((select provider_ref from public.ticket_payments where ticket_id = tk.id and status = 'paid' limit 1), ''));
  end if;
  if not exists (select 1 from public.seat_holds where event_id = p_event and user_id = uid and expires_at > now())
     or e.cancelled_at is not null or e.ends_at < now() then
    return '{"ok": false, "reason": "hold_expired"}';
  end if;
  if not private.poppin_has_room(e, uid) then return '{"ok": false, "reason": "sold_out"}'; end if;
  select * into pr from private.price_ticket(e.price_paise, 1);
  insert into public.ticket_payments (event_id, user_id, method, subtotal_paise, platform_fee_paise, gst_paise, total_paise)
  values (p_event, uid, p_method, pr.subtotal_paise, pr.platform_fee_paise, pr.gst_paise, pr.total_paise)
  on conflict (user_id, event_id) where status = 'created' do update set method = excluded.method, subtotal_paise = excluded.subtotal_paise,
    platform_fee_paise = excluded.platform_fee_paise, gst_paise = excluded.gst_paise, total_paise = excluded.total_paise
  returning id into pid;
  return jsonb_build_object('ok', true, 'paid', false, 'paymentId', pid, 'amountPaise', pr.total_paise);
end $$;

-- SERVICE ROLE ONLY: called by the payment Edge Function once money has really been captured. Idempotent.
-- If the seat cannot be given any more, the money is marked to be returned.
create function public.poppin_confirm_payment(p_payment uuid, p_user uuid, p_provider_ref text, p_amount_paise bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare p public.ticket_payments; e public.events; tk public.tickets; tid uuid; why text;
begin
  select * into p from public.ticket_payments where id = p_payment and user_id = p_user;
  if not found then raise exception 'not_found' using errcode = 'P0001'; end if;
  select * into e from public.events where id = p.event_id for update;
  select * into p from public.ticket_payments where id = p_payment for update;
  if p.status = 'paid' then
    return jsonb_build_object('ok', true, 'ticketId', p.ticket_id, 'paymentRef', p.provider_ref, 'paidPaise', p.total_paise);
  end if;
  if p.status in ('refund_due', 'refunded') then return '{"ok": false, "reason": "payment_failed"}'; end if;
  if p_provider_ref is null or p_provider_ref = '' then raise exception 'invalid' using errcode = 'P0001'; end if;
  if p_amount_paise is distinct from p.total_paise then raise exception 'amount_mismatch' using errcode = 'P0001'; end if;
  select * into tk from public.tickets where event_id = p.event_id and user_id = p_user and status in ('valid', 'used');
  why := case
    when e.cancelled_at is not null or e.ends_at < now() or p.status = 'failed' then 'payment_failed'
    when tk.id is not null then 'payment_failed' -- already holds a ticket: never charge twice
    when not private.poppin_has_room(e, p_user) then 'sold_out'
  end;
  if why is not null then
    update public.ticket_payments set status = 'refund_due', refund_paise = total_paise, provider_ref = p_provider_ref, paid_at = now() where id = p_payment;
    return jsonb_build_object('ok', false, 'reason', why);
  end if;
  tid := private.poppin_issue(p.event_id, p_user, null, p.total_paise);
  update public.ticket_payments set status = 'paid', provider_ref = p_provider_ref, ticket_id = tid, paid_at = now() where id = p_payment;
  return jsonb_build_object('ok', true, 'ticketId', tid, 'paymentRef', p_provider_ref, 'paidPaise', p.total_paise);
end $$;

-- SERVICE ROLE ONLY: refunds waiting to be sent through the payment provider.
create function public.poppin_refunds_due() returns table (payment_id uuid, provider_ref text, amount_paise bigint)
language sql stable security definer set search_path = '' as $$
  select id, provider_ref, refund_paise from public.ticket_payments where status = 'refund_due' order by created_at
$$;
create function public.poppin_mark_refunded(p_payment uuid, p_refund_ref text) returns void
language sql security definer set search_path = '' as $$
  update public.ticket_payments set status = 'refunded', refund_ref = p_refund_ref, refunded_at = now() where id = p_payment and status = 'refund_due'
$$;
-- SERVICE ROLE ONLY: for a scheduled job. Reads already do the same for the events they touch.
create function public.poppin_process_waitlists() returns integer
language plpgsql security definer set search_path = '' as $$
declare eid uuid; n integer := 0;
begin
  delete from public.seat_holds where expires_at <= now();
  for eid in select e.id from public.events e where e.ends_at > now() and e.cancelled_at is null
      and exists (select 1 from public.event_waitlist w where w.event_id = e.id) order by e.id for update loop
    perform private.poppin_refresh_waitlist(eid);
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------------------
-- Teams (2 to 4, invite code)
-- ---------------------------------------------------------------------------
create function public.poppin_my_team(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return (select private.poppin_team_json(t) from public.team_members m join public.teams t on t.id = m.team_id
          where m.event_id = p_event and m.user_id = uid and m.status <> 'invited');
end $$;

create function public.poppin_create_team(p_event uuid, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); e public.events; t public.teams; v_name text := btrim(coalesce(p_name, '')); v_code text; i integer;
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; bytes bytea;
begin
  select * into e from public.events where id = p_event and campus_id = private.my_campus() for update;
  if not found or not e.team_event or e.cancelled_at is not null or e.ends_at < now() then return '{"ok": false, "reason": "not_team_event"}'; end if;
  if char_length(v_name) not between 2 and 30 then return '{"ok": false, "reason": "name"}'; end if;
  if exists (select 1 from public.team_members where event_id = p_event and user_id = uid and status <> 'invited') then
    return '{"ok": false, "reason": "already_in_team"}';
  end if;
  loop
    bytes := extensions.gen_random_bytes(6);
    v_code := '';
    for i in 0..5 loop v_code := v_code || substr(alphabet, get_byte(bytes, i) % 32 + 1, 1); end loop;
    exit when not exists (select 1 from public.teams where code = v_code);
  end loop;
  insert into public.teams (event_id, name, code, captain_id) values (p_event, v_name, v_code, uid) returning * into t;
  delete from public.team_members where event_id = p_event and user_id = uid;
  insert into public.team_members (team_id, event_id, user_id, status) values (t.id, p_event, uid, 'captain');
  return jsonb_build_object('ok', true, 'value', private.poppin_team_json(t));
end $$;

create function public.poppin_invite(p_team uuid, p_username text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); t public.teams; other uuid; u text := lower(btrim(ltrim(btrim(coalesce(p_username, '')), '@')));
begin
  select * into t from public.teams where id = p_team;
  if not found then return '{"ok": false, "reason": "no_code"}'; end if;
  perform 1 from public.events where id = t.event_id for update;
  if t.captain_id <> uid then return '{"ok": false, "reason": "not_captain"}'; end if;
  select user_id into other from public.profiles where lower(username) = u and campus_id = private.my_campus();
  if other is null or other = uid or private.blocked_between(uid, other)
     or exists (select 1 from public.team_members where team_id = p_team and user_id = other) then
    return '{"ok": false, "reason": "unknown_user"}';
  end if;
  if (select count(*) from public.team_members where team_id = p_team) >= 4 then return '{"ok": false, "reason": "full"}'; end if;
  insert into public.team_members (team_id, event_id, user_id, status) values (p_team, t.event_id, other, 'invited');
  return jsonb_build_object('ok', true, 'value', private.poppin_team_json(t));
end $$;

-- A code only works on your campus, for a live event, and never across a block.
create function private.poppin_team_by_code(p_code text) returns public.teams
language sql stable security definer set search_path = '' as $$
  select t.* from public.teams t join public.events e on e.id = t.event_id
  where t.code = upper(btrim(coalesce(p_code, ''))) and e.campus_id = private.my_campus() and e.cancelled_at is null and e.ends_at >= now()
    and not exists (select 1 from public.team_members m where m.team_id = t.id and m.user_id <> (select auth.uid()) and private.blocked_between((select auth.uid()), m.user_id))
$$;

create function public.poppin_lookup_team(p_code text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user(); t public.teams; n integer;
begin
  t := private.poppin_team_by_code(p_code);
  if t.id is null or exists (select 1 from public.team_members where team_id = t.id and user_id = uid and status <> 'invited') then return null; end if;
  select count(*) into n from public.team_members where team_id = t.id;
  return jsonb_build_object('name', t.name, 'captainName', private.poppin_name(t.captain_id), 'memberCount', n, 'maxSize', 4, 'spotsOpen', 4 - n);
end $$;

create function public.poppin_join_team(p_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); t public.teams; e public.events; invited boolean; has_ticket boolean;
begin
  t := private.poppin_team_by_code(p_code);
  if t.id is null then return '{"ok": false, "reason": "no_code"}'; end if;
  select * into e from public.events where id = t.event_id for update;
  perform private.poppin_refresh_waitlist(e.id);
  if exists (select 1 from public.team_members where event_id = e.id and user_id = uid and status <> 'invited') then
    return '{"ok": false, "reason": "already_in_team"}';
  end if;
  invited := exists (select 1 from public.team_members where team_id = t.id and user_id = uid);
  if not invited and (select count(*) from public.team_members where team_id = t.id) >= 4 then return '{"ok": false, "reason": "full"}'; end if;
  if e.price_paise is not null then return '{"ok": false, "reason": "payment_required"}'; end if;
  has_ticket := exists (select 1 from public.tickets where event_id = e.id and user_id = uid and status in ('valid', 'used'));
  -- 'full' also means the event itself has no seat left.
  if not has_ticket and not private.poppin_has_room(e, uid) then return '{"ok": false, "reason": "full"}'; end if;
  delete from public.team_members where event_id = e.id and user_id = uid;
  insert into public.team_members (team_id, event_id, user_id, status) values (t.id, e.id, uid, 'accepted');
  return jsonb_build_object('ok', true, 'value', jsonb_build_object('ticketId', private.poppin_issue(e.id, uid, t.id, null)));
end $$;

create function public.poppin_register_team(p_team uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); t public.teams; e public.events; needed integer; m uuid; mine uuid; got uuid;
begin
  select * into t from public.teams where id = p_team;
  if not found then raise exception 'not_found' using errcode = 'P0001'; end if;
  select * into e from public.events where id = t.event_id for update;
  if t.captain_id <> uid then return '{"ok": false, "reason": "not_captain"}'; end if;
  if (select count(*) from public.team_members where team_id = p_team and status <> 'invited') < 2 then return '{"ok": false, "reason": "not_ready"}'; end if;
  if e.price_paise is not null then return '{"ok": false, "reason": "payment_required"}'; end if;
  if e.cancelled_at is not null then raise exception 'cancelled' using errcode = 'P0001'; end if;
  if e.ends_at < now() then raise exception 'ended' using errcode = 'P0001'; end if;
  perform private.poppin_refresh_waitlist(e.id);
  select count(*) into needed from public.team_members tm where tm.team_id = p_team and tm.status <> 'invited'
    and not exists (select 1 from public.tickets k where k.event_id = e.id and k.user_id = tm.user_id and k.status in ('valid', 'used'));
  if e.capacity is not null and needed > 0 and private.poppin_taken(e.id, null) + needed > e.capacity then
    raise exception 'event_full' using errcode = 'P0001';
  end if;
  for m in select user_id from public.team_members where team_id = p_team and status <> 'invited' loop
    got := private.poppin_issue(e.id, m, p_team, null);
    if m = uid then mine := got; end if;
  end loop;
  update public.teams set registered_at = coalesce(registered_at, now()) where id = p_team;
  return jsonb_build_object('ok', true, 'ticketId', mine);
end $$;

-- ---------------------------------------------------------------------------
-- Results and ratings
-- ---------------------------------------------------------------------------
create function public.poppin_results(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user(); e public.events; tk uuid; mp public.event_placements; c public.certificates; base jsonb;
begin
  select * into e from public.events where id = p_event and campus_id = private.my_campus();
  if not found then return null; end if;
  base := jsonb_build_object('eventId', e.id, 'eventTitle', e.title, 'hostName', e.host_name, 'published', e.results_published_at is not null,
    'podium', '[]'::jsonb, 'myRating', (select stars from public.event_ratings where event_id = p_event and user_id = uid));
  if e.results_published_at is null then return base; end if;
  select id into tk from public.tickets where event_id = p_event and user_id = uid;
  select * into mp from public.event_placements where event_id = p_event and tk = any (ticket_ids) order by place limit 1;
  select * into c from public.certificates where event_id = p_event and user_id = uid;
  base := base || jsonb_build_object('podium', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('place', place, 'teamName', team_name,
      'membersLabel', members_label, 'project', project)) order by place, position) from public.event_placements where event_id = p_event), '[]'::jsonb));
  if mp.event_id is not null then
    base := base || jsonb_build_object('myPlacement', jsonb_strip_nulls(jsonb_build_object('place', mp.place, 'teamName', mp.team_name,
      'ofTeams', e.results_of_teams, 'project', mp.project)));
  end if;
  if c.id is not null then
    base := base || jsonb_build_object('certificate', jsonb_build_object('title', c.title, 'signedBy', c.issued_by, 'verifyCode', c.verify_code, 'addedToProfile', true));
  end if;
  return base;
end $$;

-- Only people who held a ticket, after the event started. Anything else is ignored.
create function public.poppin_rate(p_event uuid, p_stars integer) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  if p_stars is null or p_stars not between 1 and 5 then return; end if;
  if not exists (select 1 from public.events e join public.tickets t on t.event_id = e.id
      where e.id = p_event and e.starts_at <= now() and e.cancelled_at is null and t.user_id = uid and t.status in ('valid', 'used')) then return; end if;
  insert into public.event_ratings (event_id, user_id, stars) values (p_event, uid, p_stars)
  on conflict (event_id, user_id) do update set stars = excluded.stars;
end $$;

-- ---------------------------------------------------------------------------
-- Host consoles (CH4 / CH5): staff of the hosting club or college, or the club's student lead
-- ---------------------------------------------------------------------------
create function private.poppin_host_summary(e public.events) returns jsonb
language sql stable security definer set search_path = '' as $$
  select private.poppin_summary(e) || jsonb_build_object(
    'attendeeCount', (select count(*) from public.tickets where event_id = e.id and status in ('valid', 'used')),
    'checkedInCount', (select count(*) from public.tickets where event_id = e.id and status = 'used'),
    'waitlistCount', (select count(*) from public.event_waitlist where event_id = e.id and offered_at is null))
$$;

create function public.poppin_host_events() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if (select auth.uid()) is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  if not exists (select 1 from public.staff_members where user_id = (select auth.uid()) and active and role in ('college_admin', 'club_lead', 'club_coordinator'))
     and not exists (select 1 from public.club_members where user_id = (select auth.uid()) and private.poppin_leads(club_id)) then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(private.poppin_host_summary(e) order by e.starts_at desc) from public.events e
    where private.poppin_can_host(e.campus_id, e.host_club_id)), '[]'::jsonb);
end $$;

create function public.poppin_host_event(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events := private.poppin_require_host(p_event);
begin
  perform private.poppin_refresh_waitlist(p_event);
  return private.poppin_detail(e);
end $$;

create function public.poppin_host_create_event(p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := (select auth.uid()); s public.staff_members; club public.clubs; v_club uuid := nullif(p_input ->> 'hostClubId', '')::uuid;
  v_campus uuid; v_host text; v_title text := btrim(coalesce(p_input ->> 'title', '')); v_starts timestamptz; v_ends timestamptz;
  v_capacity integer := (p_input ->> 'capacity')::integer; v_price bigint; eid uuid;
begin
  if uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  select * into s from public.staff_members where user_id = uid and active;
  if v_club is null then
    if s.role in ('club_lead', 'club_coordinator') then v_club := s.club_id;
    elsif s.user_id is null and (select count(*) from public.club_members where user_id = uid and private.poppin_leads(club_id)) = 1 then
      select club_id into v_club from public.club_members where user_id = uid and private.poppin_leads(club_id);
    end if;
  end if;
  if v_club is not null then
    select * into club from public.clubs where id = v_club;
    if not found or not private.poppin_can_host(club.campus_id, v_club) then raise exception 'forbidden' using errcode = '42501'; end if;
    v_campus := club.campus_id; v_host := club.name;
  else
    if s.role is distinct from 'college_admin' or s.campus_id is null then raise exception 'forbidden' using errcode = '42501'; end if;
    v_campus := s.campus_id;
    select name into v_host from public.campuses where id = v_campus;
  end if;

  v_starts := private.poppin_at((p_input ->> 'startsAt')::bigint);
  v_ends := private.poppin_at((p_input ->> 'endsAt')::bigint);
  if char_length(v_title) not between 3 and 120 then return '{"ok": false, "reason": "title"}'; end if;
  if v_starts is null or v_ends is null or v_ends <= v_starts then return '{"ok": false, "reason": "time"}'; end if;
  if p_input ->> 'ticketKind' = 'paid' then
    v_price := (p_input ->> 'pricePaise')::bigint;
    if v_price is null or v_price <= 0 then return '{"ok": false, "reason": "price"}'; end if;
  end if;
  if v_capacity is not null and v_capacity < 1 then return '{"ok": false, "reason": "capacity"}'; end if;
  if coalesce(p_input ->> 'category', '') not in ('Tech', 'Cultural', 'Sports', 'Workshop', 'Fest')
     or char_length(btrim(coalesce(p_input ->> 'venue', ''))) not between 1 and 160 then
    raise exception 'invalid' using errcode = 'P0001';
  end if;
  insert into public.events (campus_id, host_club_id, host_name, host_verified, title, category, description, rules, venue,
    starts_at, ends_at, doors_at, rsvp_by, capacity, price_paise, team_event, created_by)
  values (v_campus, v_club, v_host, coalesce(club.official, true), v_title, p_input ->> 'category', coalesce(p_input ->> 'description', ''),
    coalesce(p_input ->> 'rules', ''), btrim(p_input ->> 'venue'), v_starts, v_ends,
    coalesce(private.poppin_at((p_input ->> 'doorsAt')::bigint), v_starts - interval '30 minutes'),
    coalesce(private.poppin_at((p_input ->> 'rsvpBy')::bigint), v_starts), v_capacity, v_price,
    coalesce((p_input ->> 'teamEvent')::boolean, false), uid)
  returning id into eid;
  perform private.audit('event.create', 'event', eid::text, jsonb_build_object('price_paise', v_price));
  return jsonb_build_object('ok', true, 'id', eid);
end $$;

-- Cancelling refunds every paid ticket in full.
create function public.poppin_host_cancel_event(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events := private.poppin_require_host(p_event); refunded integer;
begin
  if e.cancelled_at is not null then return jsonb_build_object('refundedCount', 0); end if;
  if e.ends_at < now() then raise exception 'ended' using errcode = 'P0001'; end if;
  update public.events set cancelled_at = now() where id = p_event;
  update public.ticket_payments pay set status = 'refund_due', refund_paise = pay.total_paise
  from public.tickets t where t.id = pay.ticket_id and t.event_id = p_event and t.status = 'valid' and pay.status = 'paid';
  update public.tickets set status = 'refunded' where event_id = p_event and status = 'valid' and paid_paise is not null;
  get diagnostics refunded = row_count;
  update public.tickets set status = 'cancelled' where event_id = p_event and status = 'valid';
  update public.ticket_payments set status = 'failed' where event_id = p_event and status = 'created';
  delete from public.event_waitlist where event_id = p_event;
  delete from public.seat_holds where event_id = p_event;
  perform private.audit('event.cancel', 'event', p_event::text, jsonb_build_object('refunded', refunded));
  return jsonb_build_object('refundedCount', refunded);
end $$;

-- Names only: never phone, email or date of birth.
create function public.poppin_host_attendees(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.poppin_require_host(p_event);
  return coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('ticketId', t.id, 'name', private.poppin_name(t.user_id),
      'initials', private.poppin_initials(private.poppin_name(t.user_id)), 'teamName', (select name from public.teams where id = t.team_id),
      'status', case t.status when 'used' then 'checked_in' when 'valid' then 'going' else 'cancelled' end,
      'checkedInAt', private.poppin_ms(t.checked_in_at))) order by private.poppin_name(t.user_id), t.id)
    from public.tickets t where t.event_id = p_event), '[]'::jsonb);
end $$;

-- Everything a scanner needs to verify without a network.
create function public.poppin_host_snapshot(p_event uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.poppin_require_host(p_event);
  perform private.audit('event.checkin_snapshot', 'event', p_event::text);
  return jsonb_build_object('eventId', p_event, 'takenAtMs', private.poppin_ms(now()),
    'tickets', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('ticketId', t.id, 'secret', s.secret,
        'holderName', private.poppin_name(t.user_id), 'teamName', (select name from public.teams where id = t.team_id), 'checkedIn', t.status = 'used')) order by t.id)
      from public.tickets t join private.ticket_secrets s on s.ticket_id = t.id where t.event_id = p_event and t.status in ('valid', 'used')), '[]'::jsonb));
end $$;

-- One scan, judged at p_at. The earliest accepted scan of a ticket is the one that is kept.
create function private.poppin_checkin(e public.events, p_payload text, p_at timestamptz) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m text[]; tid uuid; win bigint; cur bigint; tk public.tickets; sec text; who jsonb; host boolean; at_ms bigint := private.poppin_ms(p_at);
begin
  m := regexp_match(btrim(coalesce(p_payload, '')), '^b3:([^:]+):([0-9]{1,12}):([0-9a-z]+)$');
  if m is null then return '{"ok": false, "reason": "malformed"}'; end if;
  begin tid := m[1]::uuid; exception when others then tid := null; end;
  select * into tk from public.tickets where id = tid;
  if tk.id is null then return jsonb_build_object('ok', false, 'reason', 'unknown_ticket', 'ticketId', m[1]); end if;
  who := jsonb_strip_nulls(jsonb_build_object('ticketId', tk.id, 'holderName', private.poppin_name(tk.user_id),
    'teamName', (select name from public.teams where id = tk.team_id)));
  if tk.event_id <> e.id then
    -- Do not name the holder of a ticket for an event this person does not run.
    select private.poppin_can_host(x.campus_id, x.host_club_id) into host from public.events x where x.id = tk.event_id;
    if not host then who := who - 'holderName'; end if;
    return (who - 'teamName') || '{"ok": false, "reason": "wrong_event"}';
  end if;
  select secret into sec from private.ticket_secrets where ticket_id = tk.id;
  win := m[2]::bigint;
  cur := at_ms / 60000;
  if sec is null or private.poppin_qr_sig(sec, m[1], win) <> m[3] or win > cur + 1 then
    return jsonb_build_object('ok', false, 'reason', 'bad_signature', 'ticketId', tk.id);
  end if;
  if win < cur - 1 then
    return jsonb_build_object('ok', false, 'reason', 'expired', 'ticketId', tk.id, 'expiredMinutes', greatest(1, (at_ms - (win + 1) * 60000) / 60000));
  end if;
  if tk.status in ('cancelled', 'refunded') or e.cancelled_at is not null then return (who - 'teamName') || '{"ok": false, "reason": "cancelled"}'; end if;
  if tk.status = 'used' and p_at >= tk.checked_in_at then return (who - 'teamName') || '{"ok": false, "reason": "already_checked_in"}'; end if;
  update public.tickets set status = 'used', checked_in_at = p_at where id = tk.id;
  insert into public.checkins (ticket_id, event_id, scanned_at, scanned_by) values (tk.id, e.id, p_at, (select auth.uid()))
  on conflict (ticket_id) do update set scanned_at = excluded.scanned_at, scanned_by = excluded.scanned_by, synced_at = now();
  return who || '{"ok": true}';
end $$;

-- Online check-in is judged by the server clock.
create function public.poppin_host_checkin(p_event uuid, p_payload text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events := private.poppin_require_host(p_event);
begin
  return private.poppin_checkin(e, p_payload, now());
end $$;

-- Replays scans captured offline, oldest first; results come back in that order. p_records: [{ payload, scannedAtMs }].
create function public.poppin_host_sync(p_event uuid, p_records jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare e public.events := private.poppin_require_host(p_event); r record; out_ jsonb := '[]'::jsonb;
begin
  if p_records is null or jsonb_typeof(p_records) <> 'array' or jsonb_array_length(p_records) > 5000 then raise exception 'invalid' using errcode = 'P0001'; end if;
  for r in select x ->> 'payload' as payload, (x ->> 'scannedAtMs')::bigint as at_ms from jsonb_array_elements(p_records) with ordinality as y(x, i) order by 2, i loop
    -- A scan cannot have happened in the future.
    out_ := out_ || jsonb_build_array(private.poppin_checkin(e, r.payload, least(coalesce(private.poppin_at(r.at_ms), now()), now())));
  end loop;
  return out_;
end $$;

-- p_input: { placements: [{ place, teamName, membersLabel, ticketIds, project? }], ofTeams, certificateTitle?, signedBy? }
create function public.poppin_host_publish_results(p_event uuid, p_input jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  e public.events := private.poppin_require_host(p_event); pl jsonb := p_input -> 'placements'; of_ integer := (p_input ->> 'ofTeams')::integer;
  cert text := nullif(btrim(coalesce(p_input ->> 'certificateTitle', '')), ''); signer text := nullif(btrim(coalesce(p_input ->> 'signedBy', '')), '');
  winners uuid[]; issued integer := 0;
begin
  if e.ends_at >= now() and e.cancelled_at is null then return '{"ok": false, "reason": "not_ended"}'; end if;
  if pl is null or jsonb_typeof(pl) <> 'array' or jsonb_array_length(pl) = 0 or of_ is null or of_ < jsonb_array_length(pl) then
    return '{"ok": false, "reason": "invalid"}';
  end if;
  if exists (select 1 from jsonb_array_elements(pl) x where coalesce((x ->> 'place')::integer, 0) < 1 or btrim(coalesce(x ->> 'teamName', '')) = '') then
    return '{"ok": false, "reason": "invalid"}';
  end if;
  select coalesce(array_agg(distinct i::uuid), '{}') into winners
  from jsonb_array_elements(pl) x, jsonb_array_elements_text(coalesce(x -> 'ticketIds', '[]'::jsonb)) i;
  if (select count(*) from public.tickets where event_id = p_event and status in ('valid', 'used') and id = any (winners)) <> cardinality(winners) then
    return '{"ok": false, "reason": "invalid"}';
  end if;
  delete from public.event_placements where event_id = p_event;
  insert into public.event_placements (event_id, position, place, team_name, members_label, project, ticket_ids)
  select p_event, i, (x ->> 'place')::integer, btrim(x ->> 'teamName'), coalesce(x ->> 'membersLabel', ''), nullif(x ->> 'project', ''),
    coalesce((select array_agg(v::uuid) from jsonb_array_elements_text(coalesce(x -> 'ticketIds', '[]'::jsonb)) v), '{}')
  from jsonb_array_elements(pl) with ordinality as y(x, i);
  update public.events set results_published_at = now(), results_of_teams = of_, certificate_title = cert, signed_by = signer where id = p_event;
  -- Certificates follow the latest published list.
  delete from public.certificates c where c.event_id = p_event
    and (cert is null or c.user_id not in (select user_id from public.tickets where id = any (winners)));
  if cert is not null then
    insert into public.certificates (event_id, user_id, title, issued_by, verify_code)
    select p_event, t.user_id, cert, coalesce(signer, e.host_name), 'B3-' || upper(encode(extensions.gen_random_bytes(6), 'hex'))
    from public.tickets t where t.id = any (winners)
    on conflict (event_id, user_id) do update set title = excluded.title, issued_by = excluded.issued_by;
    get diagnostics issued = row_count;
  end if;
  perform private.audit('event.publish_results', 'event', p_event::text, jsonb_build_object('certificates', issued));
  return jsonb_build_object('ok', true, 'certificatesIssued', issued);
end $$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------
grant execute on function private.poppin_event_on_my_campus(uuid), private.poppin_in_team(uuid) to authenticated;

grant execute on function
  public.poppin_events(text, text), public.poppin_event(uuid), public.poppin_rsvp(uuid), public.poppin_cancel_rsvp(uuid),
  public.poppin_ticket(uuid), public.poppin_my_tickets(), public.poppin_my_certificates(), public.poppin_quote(uuid),
  public.poppin_create_order(uuid, text), public.poppin_my_team(uuid), public.poppin_create_team(uuid, text),
  public.poppin_invite(uuid, text), public.poppin_lookup_team(text), public.poppin_join_team(text), public.poppin_register_team(uuid),
  public.poppin_results(uuid), public.poppin_rate(uuid, integer), public.poppin_host_events(), public.poppin_host_event(uuid),
  public.poppin_host_create_event(jsonb), public.poppin_host_cancel_event(uuid), public.poppin_host_attendees(uuid),
  public.poppin_host_snapshot(uuid), public.poppin_host_checkin(uuid, text), public.poppin_host_sync(uuid, jsonb),
  public.poppin_host_publish_results(uuid, jsonb)
to authenticated;

grant execute on function
  public.poppin_confirm_payment(uuid, uuid, text, bigint), public.poppin_refunds_due(), public.poppin_mark_refunded(uuid, text),
  public.poppin_process_waitlists()
to service_role;
