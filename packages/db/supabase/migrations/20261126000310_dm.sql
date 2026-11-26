-- DMs: one-to-one chats, message requests for strangers, read receipts, blocking, squads with polls, unread counts.
-- Needs 20261126000300_crew.sql (live_signals and shared helpers).
-- Privacy: no table here has any client grant or policy. Messages are reachable only through functions that check
-- the caller is a participant. Ops and college admins get no read path.

create table public.dm_chats (
  id uuid primary key default gen_random_uuid(),
  user_low uuid not null references public.users (id) on delete cascade,
  user_high uuid not null references public.users (id) on delete cascade,
  /** new: nothing sent. request: waiting for the other side. ignored: looks like 'request' to the sender. open. */
  status text not null default 'new' check (status in ('new', 'request', 'ignored', 'open')),
  requester uuid references public.users (id) on delete cascade,
  last_message_at timestamptz,
  seed boolean not null default false,
  created_at timestamptz not null default clock_timestamp(),
  unique (user_low, user_high),
  check (user_low < user_high),
  check (status not in ('request', 'ignored') or requester is not null)
);
create index dm_chats_high_idx on public.dm_chats (user_high);
alter table public.dm_chats enable row level security;

create table public.dm_chat_members (
  chat_id uuid not null references public.dm_chats (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  muted boolean not null default false,
  last_read_at timestamptz,
  primary key (chat_id, user_id)
);
create index dm_chat_members_user_idx on public.dm_chat_members (user_id);
alter table public.dm_chat_members enable row level security;

create table public.dm_messages (
  id uuid primary key default gen_random_uuid(),
  chat_id uuid not null references public.dm_chats (id) on delete cascade,
  sender_id uuid not null references public.users (id) on delete cascade,
  kind text not null default 'text' check (kind in ('text', 'photo')),
  body text check (char_length(body) between 1 and 2000),
  photo_name text check (char_length(photo_name) <= 200),
  post_id uuid,  -- Tea owns posts and media: no foreign keys
  media_id uuid,
  /** Set when the recipient reads it, and only if their receipts are on and the chat is accepted. */
  read_at timestamptz,
  seed boolean not null default false,
  created_at timestamptz not null default clock_timestamp(),
  check ((kind = 'text') = (body is not null)),
  check (kind <> 'photo' or photo_name is not null)
);
create index dm_messages_chat_idx on public.dm_messages (chat_id, created_at desc);
alter table public.dm_messages enable row level security;

-- One row per message request sent, for the daily limit.
create table public.dm_request_log (
  id bigint generated always as identity primary key,
  sender_id uuid not null references public.users (id) on delete cascade,
  sent_at timestamptz not null default clock_timestamp()
);
create index dm_request_log_idx on public.dm_request_log (sender_id, sent_at);
alter table public.dm_request_log enable row level security;

create table public.dm_prefs (
  user_id uuid primary key references public.users (id) on delete cascade,
  read_receipts boolean not null default true
);
alter table public.dm_prefs enable row level security;

create table public.squads (
  id uuid primary key default gen_random_uuid(),
  campus_id uuid not null references public.campuses (id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 60),
  max_members integer not null default 8 check (max_members between 2 and 8),
  event_id text,
  event_title text check (char_length(event_title) <= 140),
  event_at timestamptz,
  created_by uuid references public.users (id) on delete set null,
  seed boolean not null default false,
  created_at timestamptz not null default clock_timestamp()
);
alter table public.squads enable row level security;

create table public.squad_members (
  squad_id uuid not null references public.squads (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  muted boolean not null default false,
  last_read_at timestamptz,
  joined_at timestamptz not null default clock_timestamp(),
  primary key (squad_id, user_id)
);
create index squad_members_user_idx on public.squad_members (user_id);
alter table public.squad_members enable row level security;

create table public.squad_messages (
  id uuid primary key default gen_random_uuid(),
  squad_id uuid not null references public.squads (id) on delete cascade,
  sender_id uuid references public.users (id) on delete cascade,
  system boolean not null default false,
  body text not null check (char_length(body) between 1 and 2000),
  seed boolean not null default false,
  created_at timestamptz not null default clock_timestamp(),
  check (system or sender_id is not null)
);
create index squad_messages_idx on public.squad_messages (squad_id, created_at desc);
alter table public.squad_messages enable row level security;

create table public.squad_polls (
  id uuid primary key default gen_random_uuid(),
  squad_id uuid not null references public.squads (id) on delete cascade,
  created_by uuid references public.users (id) on delete cascade,
  question text not null check (char_length(btrim(question)) between 1 and 140),
  created_at timestamptz not null default clock_timestamp()
);
alter table public.squad_polls enable row level security;

create table public.squad_poll_options (
  id uuid primary key default gen_random_uuid(),
  poll_id uuid not null references public.squad_polls (id) on delete cascade,
  position smallint not null,
  label text not null check (char_length(btrim(label)) between 1 and 80),
  unique (poll_id, position),
  unique (poll_id, id)
);
alter table public.squad_poll_options enable row level security;

create table public.squad_poll_votes (
  poll_id uuid not null references public.squad_polls (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  option_id uuid not null,
  primary key (poll_id, user_id),
  foreign key (poll_id, option_id) references public.squad_poll_options (poll_id, id) on delete cascade
);
alter table public.squad_poll_votes enable row level security;

create table public.squad_invites (
  token text primary key,
  squad_id uuid not null references public.squads (id) on delete cascade,
  created_by uuid not null references public.users (id) on delete cascade,
  expires_at timestamptz not null default now() + interval '24 hours'
);
alter table public.squad_invites enable row level security;

-- ---------------------------------------------------------------------------
-- Rules (mirror @bunk3d/core dm.ts)
-- ---------------------------------------------------------------------------
-- Start of the current day in India: the request limit resets at midnight IST.
create function private.ist_day_start(p_at timestamptz) returns timestamptz
language sql immutable set search_path = '' as $$
  select date_trunc('day', p_at at time zone 'Asia/Kolkata') at time zone 'Asia/Kolkata'
$$;

create function private.dm_requests_today(uid uuid) returns integer
language sql stable security definer set search_path = '' as $$
  select count(*)::integer from public.dm_request_log where sender_id = uid and sent_at >= private.ist_day_start(clock_timestamp())
$$;

create function private.dm_resets_ms() returns bigint
language sql stable set search_path = '' as $$
  select private.crew_ms(private.ist_day_start(clock_timestamp()) + interval '24 hours')
$$;

create function private.shares_club(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.club_members x join public.club_members y on y.club_id = x.club_id
                 where x.user_id = a and y.user_id = b and x.state = 'joined' and y.state = 'joined')
$$;

create function private.is_user_verified(uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select verified_status = 'verified' from public.users where id = uid), false)
$$;

create function private.receipts_on(uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select read_receipts from public.dm_prefs where user_id = uid), true)
$$;

create function private.dm_other(c public.dm_chats, me uuid) returns uuid
language sql immutable set search_path = '' as $$ select case when c.user_low = me then c.user_high else c.user_low end $$;

-- Accepted, or the two share a club.
create function private.dm_accepted(c public.dm_chats) returns boolean
language sql stable security definer set search_path = '' as $$
  select c.status = 'open' or private.shares_club(c.user_low, c.user_high)
$$;

-- What the sender may do: locked | cannot_send | direct | request_pending | request_limit | new_request.
create function private.dm_mode(c public.dm_chats, me uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare other uuid := private.dm_other(c, me);
begin
  if not private.is_user_verified(me) then return 'locked'; end if;
  if private.blocked_between(me, other) or private.restriction(me) in ('banned', 'removed')
     or private.restriction(other) = 'removed' or not private.is_user_verified(other) then return 'cannot_send'; end if;
  if private.dm_accepted(c) or (c.status in ('request', 'ignored') and c.requester <> me) then return 'direct'; end if;
  if c.status in ('request', 'ignored') then return 'request_pending'; end if;
  if private.dm_requests_today(me) >= 20 then return 'request_limit'; end if;
  return 'new_request';
end $$;

-- Someone you can start or open a chat with: on your campus, or already in a chat with you.
create function private.dm_known(me uuid, other uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select me <> other and (
    exists (select 1 from public.profiles p where p.user_id = other and p.campus_id = (select campus_id from public.users where id = me))
    or exists (select 1 from public.dm_chats c where c.user_low = least(me, other) and c.user_high = greatest(me, other)))
$$;

create function private.dm_chat_for(me uuid, other uuid) returns public.dm_chats
language plpgsql security definer set search_path = '' as $$
declare c public.dm_chats;
begin
  insert into public.dm_chats (user_low, user_high) values (least(me, other), greatest(me, other)) on conflict (user_low, user_high) do nothing;
  select * into c from public.dm_chats where user_low = least(me, other) and user_high = greatest(me, other) for update;
  insert into public.dm_chat_members (chat_id, user_id) values (c.id, c.user_low), (c.id, c.user_high) on conflict do nothing;
  return c;
end $$;

-- The caller's chat, or 'Chat not found' (the same answer whether it does not exist or is someone else's).
create function private.require_chat(p_chat uuid, me uuid) returns public.dm_chats
language plpgsql stable security definer set search_path = '' as $$
declare c public.dm_chats;
begin
  select * into c from public.dm_chats where id = p_chat and me in (user_low, user_high);
  if not found then raise exception 'Chat not found' using errcode = 'P0001'; end if;
  return c;
end $$;

create function private.dm_message_json(m public.dm_messages, me uuid, p_receipts boolean) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object(
    'id', m.id, 'mine', m.sender_id = me, 'kind', m.kind, 'text', m.body,
    'photo', case when m.kind = 'photo' then jsonb_build_object('name', m.photo_name, 'postId', m.post_id, 'mediaId', m.media_id) end,
    'atMs', private.crew_ms(m.created_at),
    'readAtMs', case when p_receipts and m.sender_id = me then private.crew_ms(m.read_at) end,
    'seed', case when m.seed then true end))
$$;

create function private.dm_send(p_recipient uuid, p_kind text, p_body text, p_photo_name text, p_post uuid, p_media uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); c public.dm_chats; mode text; m public.dm_messages; as_request boolean := false;
begin
  if not private.is_verified() then return jsonb_build_object('ok', false, 'reason', 'locked'); end if;
  if p_recipient is null or not private.dm_known(uid, p_recipient) then raise exception 'Person not found' using errcode = 'P0001'; end if;
  if private.blocked_between(uid, p_recipient) then return jsonb_build_object('ok', false, 'reason', 'cannot_send'); end if;
  -- One send at a time per sender, so the daily limit cannot be raced past.
  perform pg_advisory_xact_lock(hashtextextended('dm_send:' || uid::text, 0));
  c := private.dm_chat_for(uid, p_recipient);
  mode := private.dm_mode(c, uid);
  if mode in ('locked', 'cannot_send', 'request_pending') then return jsonb_build_object('ok', false, 'reason', mode); end if;
  if mode = 'request_limit' then return jsonb_build_object('ok', false, 'reason', mode, 'resetsAtMs', private.dm_resets_ms()); end if;
  if mode = 'new_request' then
    as_request := true;
    update public.dm_chats set status = 'request', requester = uid where id = c.id;
    insert into public.dm_request_log (sender_id) values (uid);
  elsif c.status <> 'open' then
    -- Sharing a club, or replying to someone's request, opens the chat.
    update public.dm_chats set status = 'open' where id = c.id;
  end if;
  insert into public.dm_messages (chat_id, sender_id, kind, body, photo_name, post_id, media_id)
  values (c.id, uid, p_kind, p_body, p_photo_name, p_post, p_media) returning * into m;
  update public.dm_chats set last_message_at = m.created_at where id = c.id;
  update public.dm_chat_members set last_read_at = m.created_at where chat_id = c.id and user_id = uid;
  perform private.crew_signal(uid, 'dm');
  perform private.crew_signal(p_recipient, 'dm');
  return jsonb_build_object('ok', true, 'chatId', c.id, 'message', private.dm_message_json(m, uid, false), 'asRequest', as_request);
end $$;

-- ---------------------------------------------------------------------------
-- Chat list, requests, unread
-- ---------------------------------------------------------------------------
create function private.dm_request_rows(me uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
      'id', c.id, 'userId', c.requester, 'name', private.crew_person_name(c.requester), 'initials', private.crew_initials(private.crew_person_name(c.requester)),
      'verified', private.is_user_verified(c.requester),
      'preview', (select case when m.kind = 'photo' then 'Sent a photo' else '“' || left(m.body, 140) || '”' end
                    from public.dm_messages m where m.chat_id = c.id order by m.created_at limit 1),
      'atMs', private.crew_ms(c.last_message_at),
      'seed', case when c.seed then true end)) order by c.last_message_at desc), '[]'::jsonb)
  from public.dm_chats c
  where me in (c.user_low, c.user_high) and c.status = 'request' and c.requester <> me
    and not private.shares_club(c.user_low, c.user_high)
    and not private.blocked_between(c.user_low, c.user_high)
    and private.restriction(c.requester) <> 'removed'
$$;

create function private.dm_rows(me uuid) returns table (at timestamptz, item jsonb)
language sql stable security definer set search_path = '' as $$
  -- People
  select c.last_message_at, jsonb_strip_nulls(jsonb_build_object(
      'id', c.id, 'kind', 'person', 'userId', o.id, 'name', private.crew_person_name(o.id), 'initials', private.crew_initials(private.crew_person_name(o.id)),
      'lastMessage', case when last.kind = 'photo' then case when last.sender_id = me then 'You sent a photo' else 'Sent a photo' end
                          else case when last.sender_id = me then 'You: ' else '' end || last.body end,
      'lastAtMs', private.crew_ms(c.last_message_at),
      'unread', (select count(*) from public.dm_messages x where x.chat_id = c.id and x.sender_id <> me
                  and (mm.last_read_at is null or x.created_at > mm.last_read_at)),
      'online', false, 'verified', private.is_user_verified(o.id),
      'seed', case when c.seed then true end))
  from public.dm_chats c
  cross join lateral (select private.dm_other(c, me) as id) o
  join lateral (select * from public.dm_messages x where x.chat_id = c.id order by x.created_at desc limit 1) last on true
  left join public.dm_chat_members mm on mm.chat_id = c.id and mm.user_id = me
  where me in (c.user_low, c.user_high) and (c.status = 'open' or c.requester = me or private.shares_club(c.user_low, c.user_high))
  union all
  -- Squads
  select coalesce(last.created_at, s.created_at), jsonb_strip_nulls(jsonb_build_object(
      'id', s.id, 'kind', 'squad', 'name', s.name, 'initials', private.crew_initials(s.name, 3), 'tint', '#D4FF3A',
      'tag', 'SQUAD · ' || (select count(*) from public.squad_members x where x.squad_id = s.id),
      'lastMessage', coalesce(case when last.system then last.body
                                   else case when last.sender_id = me then 'You' else split_part(private.crew_person_name(last.sender_id), ' ', 1) end || ': ' || last.body end, ''),
      'lastAtMs', private.crew_ms(coalesce(last.created_at, s.created_at)),
      'unread', (select count(*) from public.squad_messages x where x.squad_id = s.id and not x.system and x.sender_id <> me
                  and x.created_at > coalesce(sm.last_read_at, sm.joined_at) and not private.blocked_between(me, x.sender_id)),
      'seed', case when s.seed then true end))
  from public.squad_members sm
  join public.squads s on s.id = sm.squad_id
  left join lateral (select * from public.squad_messages x where x.squad_id = s.id
                      and (x.sender_id is null or not private.blocked_between(me, x.sender_id)) order by x.created_at desc limit 1) last on true
  where sm.user_id = me
  union all
  -- Club channels: #general, announcement channels, and any channel you have posted in.
  select last.created_at, jsonb_strip_nulls(jsonb_build_object(
      'id', 'club-' || k.id || '-' || h.slug, 'kind', 'club', 'name', k.name, 'initials', k.short, 'tint', k.tint,
      'channel', '#' || h.slug, 'clubId', k.id, 'channelId', h.slug,
      'lastMessage', case when last.sender_id = me then 'You' else split_part(private.crew_person_name(last.sender_id), ' ', 1) end
        || case when last.sender_id <> me and exists (select 1 from public.club_members a where a.club_id = k.id and a.user_id = last.sender_id
                  and a.state = 'joined' and a.role in ('lead', 'coordinator')) then ' (admin)' else '' end
        || ': ' || last.body,
      'lastAtMs', private.crew_ms(last.created_at),
      'unread', (select count(*) from public.club_messages x where x.channel_id = h.id and x.sender_id <> me
                  and x.created_at > coalesce(r.last_read_at, cm.joined_at) and not private.blocked_between(me, x.sender_id)),
      'seed', case when k.seed then true end))
  from public.club_members cm
  join public.clubs k on k.id = cm.club_id
  join public.club_channels h on h.club_id = k.id
  left join public.club_channel_reads r on r.channel_id = h.id and r.user_id = me
  join lateral (select * from public.club_messages x where x.channel_id = h.id and not private.blocked_between(me, x.sender_id)
                 order by x.created_at desc limit 1) last on true
  where cm.user_id = me and cm.state = 'joined' and (h.slug = 'general' or h.admin_only or coalesce(r.posted, false))
$$;

create function public.dm_list_chats() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  if not private.is_verified() then return jsonb_build_object('locked', true, 'rows', '[]'::jsonb, 'requestCount', 0); end if;
  return jsonb_build_object('locked', false,
    'rows', coalesce((select jsonb_agg(r.item order by r.at desc) from private.dm_rows(uid) r), '[]'::jsonb),
    'requestCount', jsonb_array_length(private.dm_request_rows(uid)));
end $$;

create function public.dm_unread_count() returns integer
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  if not private.is_verified() then return 0; end if;
  return (select count(*)::integer from private.dm_rows(uid) r where (r.item ->> 'unread')::integer > 0)
       + jsonb_array_length(private.dm_request_rows(uid));
end $$;

create function public.dm_list_requests() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  if not private.is_verified() then return '[]'::jsonb; end if;
  return private.dm_request_rows(uid);
end $$;

create function public.dm_accept_request(p_request uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.crew_require_verified();
begin
  update public.dm_chats set status = 'open'
  where id = p_request and uid in (user_low, user_high) and status in ('request', 'ignored') and requester <> uid
    and not private.blocked_between(user_low, user_high);
  if not found then raise exception 'Request not found' using errcode = 'P0001'; end if;
  perform private.crew_signal(uid, 'dm');
  return p_request;
end $$;

-- The sender is not told: nothing about their view changes and they are not signalled.
create function public.dm_ignore_request(p_request uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  update public.dm_chats set status = 'ignored'
  where id = p_request and uid in (user_low, user_high) and status = 'request' and requester <> uid;
  if found then perform private.crew_signal(uid, 'dm'); end if;
end $$;

create function public.dm_request_quota() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user(); n integer := private.dm_requests_today(uid);
begin
  return jsonb_build_object('limit', 20, 'sentToday', n, 'remaining', greatest(0, 20 - n), 'resetsAtMs', private.dm_resets_ms());
end $$;

-- ---------------------------------------------------------------------------
-- One chat
-- ---------------------------------------------------------------------------
-- Returns the chat screen and marks it read.
create function public.dm_get_chat(p_chat uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); c public.dm_chats := private.require_chat(p_chat, uid);
  other uuid := private.dm_other(c, uid); mode text; visible boolean; mm public.dm_chat_members; had_unread boolean; marked integer := 0;
begin
  select * into mm from public.dm_chat_members where chat_id = c.id and user_id = uid;
  had_unread := exists (select 1 from public.dm_messages x where x.chat_id = c.id and x.sender_id <> uid
                        and (mm.last_read_at is null or x.created_at > mm.last_read_at));
  update public.dm_chat_members set last_read_at = clock_timestamp() where chat_id = c.id and user_id = uid;
  -- A receipt is recorded only if mine are on and the chat is accepted (never for a pending request).
  if private.receipts_on(uid) and private.dm_accepted(c) and not private.blocked_between(uid, other) then
    update public.dm_messages set read_at = clock_timestamp() where chat_id = c.id and sender_id = other and read_at is null;
    get diagnostics marked = row_count;
  end if;
  if had_unread then perform private.crew_signal(uid, 'dm'); end if;
  if marked > 0 and private.receipts_on(other) then perform private.crew_signal(other, 'dm'); end if;
  mode := private.dm_mode(c, uid);
  visible := private.receipts_on(uid) and private.receipts_on(other) and private.dm_accepted(c);
  return jsonb_strip_nulls(jsonb_build_object('limitResetsAtMs', case when mode = 'request_limit' then private.dm_resets_ms() end))
    || jsonb_build_object(
      'id', c.id,
      'person', jsonb_build_object('userId', other, 'name', private.crew_person_name(other), 'initials', private.crew_initials(private.crew_person_name(other)),
                                   'verified', private.is_user_verified(other), 'online', false),
      'composer', mode,
      'messages', coalesce((select jsonb_agg(private.dm_message_json(m, uid, visible) order by m.created_at)
                            from (select * from public.dm_messages x where x.chat_id = c.id order by x.created_at desc limit 200) m), '[]'::jsonb),
      'receiptsVisible', visible,
      'myReceiptsOn', private.receipts_on(uid),
      'muted', coalesce(mm.muted, false),
      'typing', false);
end $$;

create function public.dm_open_chat(p_user uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); c public.dm_chats;
begin
  if p_user is null or not private.dm_known(uid, p_user)
     or (private.blocked_between(uid, p_user)
         and not exists (select 1 from public.dm_chats x where x.user_low = least(uid, p_user) and x.user_high = greatest(uid, p_user))) then
    raise exception 'Person not found' using errcode = 'P0001';
  end if;
  c := private.dm_chat_for(uid, p_user);
  return c.id;
end $$;

create function public.dm_send_message(p_chat uuid, p_text text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); c public.dm_chats := private.require_chat(p_chat, uid); body_ text := btrim(coalesce(p_text, ''));
begin
  if body_ = '' then return jsonb_build_object('ok', false, 'reason', 'empty'); end if;
  if char_length(body_) > 2000 then raise exception 'too_long' using errcode = 'P0001'; end if;
  return private.dm_send(private.dm_other(c, uid), 'text', body_, null, null, null);
end $$;

-- For the Tea domain: share a feed photo into a DM. Same result shape as sendMessage:
--   {ok:true, chatId, message:{id, mine, kind:'photo', photo:{name, postId?, mediaId?}, atMs}, asRequest}
--   {ok:false, reason:'locked'|'cannot_send'|'request_pending'|'request_limit'|'empty', resetsAtMs?}
create function public.dm_share_photo(p_recipient uuid, p_post uuid, p_media uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if p_post is null and p_media is null then return jsonb_build_object('ok', false, 'reason', 'empty'); end if;
  return private.dm_send(p_recipient, 'photo', null, 'Photo', p_post, p_media);
end $$;

-- The adapter's version, which also carries a display name (a photo picked from the phone has no post).
create function public.dm_send_photo(p_recipient uuid, p_post uuid, p_media uuid, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  return private.dm_send(p_recipient, 'photo', null, left(coalesce(nullif(btrim(p_name), ''), 'Photo'), 200), p_post, p_media);
end $$;

-- Campus members only. Empty query: people who share a club with you. Verified students only, both ways.
create function public.dm_search_people(p_query text) returns table (user_id uuid, name text, initials text, shares_club boolean)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare uid uuid := private.require_user(); q text := btrim(coalesce(p_query, ''));
begin
  if not private.is_verified() then return; end if;
  return query
    select p.user_id, p.name, private.crew_initials(p.name), private.shares_club(uid, p.user_id)
    from public.profiles p join public.users u on u.id = p.user_id
    where p.campus_id = private.my_campus() and u.campus_id = private.my_campus() and u.verified_status = 'verified' and p.user_id <> uid
      and not private.blocked_between(uid, p.user_id) and private.restriction(p.user_id) <> 'removed'
      and case when q = '' then private.shares_club(uid, p.user_id)
               else p.name ilike '%' || replace(replace(replace(left(q, 60), '\', '\\'), '%', '\%'), '_', '\_') || '%' end
    order by 4 desc, p.name
    limit 30;
end $$;

create function public.dm_set_read_receipts(p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  insert into public.dm_prefs (user_id, read_receipts) values (uid, coalesce(p_on, true))
  on conflict (user_id) do update set read_receipts = excluded.read_receipts;
  perform private.crew_signal(uid, 'dm');
end $$;

create function public.dm_get_read_receipts() returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  return private.receipts_on(private.require_user());
end $$;

create function public.dm_set_chat_muted(p_chat uuid, p_muted boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); c public.dm_chats := private.require_chat(p_chat, uid);
begin
  update public.dm_chat_members set muted = p_muted where chat_id = c.id and user_id = uid;
  perform private.crew_signal(uid, 'dm');
end $$;

-- Blocking ends the chat for both sides. The blocked person is not told and not signalled.
create function public.dm_block(p_chat uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); c public.dm_chats := private.require_chat(p_chat, uid);
begin
  insert into public.blocks (blocker_id, blocked_id) values (uid, private.dm_other(c, uid)) on conflict do nothing;
  perform private.crew_signal(uid, 'dm');
end $$;

-- ---------------------------------------------------------------------------
-- Squads: max 8, verified students of the same campus, joined by a 24 hour invite
-- ---------------------------------------------------------------------------
create function private.require_squad(p_squad uuid, me uuid) returns public.squads
language plpgsql stable security definer set search_path = '' as $$
declare s public.squads;
begin
  select q.* into s from public.squads q join public.squad_members m on m.squad_id = q.id and m.user_id = me where q.id = p_squad;
  if not found then raise exception 'Squad not found' using errcode = 'P0001'; end if;
  return s;
end $$;

create function private.signal_squad(p_squad uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare m record;
begin
  for m in select user_id from public.squad_members where squad_id = p_squad loop
    perform private.crew_signal(m.user_id, 'dm');
  end loop;
end $$;

create function public.create_squad(p_name text, p_event_id text default null, p_event_title text default null, p_event_at timestamptz default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.crew_require_verified(); s_id uuid; n text := btrim(coalesce(p_name, ''));
begin
  if n = '' or char_length(n) > 60 then raise exception 'invalid_name' using errcode = 'P0001'; end if;
  if private.my_campus() is null then raise exception 'campus_required' using errcode = 'P0001'; end if;
  if (select count(*) from public.squads where created_by = uid and created_at > now() - interval '1 day') >= 10 then
    raise exception 'rate_limited' using errcode = 'P0001';
  end if;
  insert into public.squads (campus_id, name, event_id, event_title, event_at, created_by)
  values (private.my_campus(), n, p_event_id, p_event_title, p_event_at, uid) returning id into s_id;
  insert into public.squad_members (squad_id, user_id) values (s_id, uid);
  perform private.crew_signal(uid, 'dm');
  return s_id;
end $$;

create function public.squad_invite(p_squad uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.crew_require_verified(); s public.squads := private.require_squad(p_squad, uid); tok text;
begin
  select token into tok from public.squad_invites where squad_id = s.id and created_by = uid and expires_at > now() + interval '23 hours' limit 1;
  if tok is null then
    delete from public.squad_invites where squad_id = s.id and expires_at <= now();
    tok := encode(extensions.gen_random_bytes(16), 'hex');
    insert into public.squad_invites (token, squad_id, created_by) values (tok, s.id, uid);
  end if;
  return tok;
end $$;

create function public.join_squad(p_token text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.crew_require_verified(); i public.squad_invites; s public.squads;
begin
  select * into i from public.squad_invites where token = p_token and expires_at > now();
  if not found then raise exception 'invite_invalid' using errcode = 'P0001'; end if;
  select * into s from public.squads where id = i.squad_id for update;
  -- The inviter must still be in the squad. Another campus gets the same answer as a bad link.
  if s.campus_id is distinct from private.my_campus()
     or not exists (select 1 from public.squad_members where squad_id = s.id and user_id = i.created_by)
     or private.blocked_between(uid, i.created_by) then
    raise exception 'invite_invalid' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.squad_members where squad_id = s.id and user_id = uid) then return s.id; end if;
  if (select count(*) from public.squad_members where squad_id = s.id) >= s.max_members then raise exception 'squad_full' using errcode = 'P0001'; end if;
  insert into public.squad_members (squad_id, user_id) values (s.id, uid);
  insert into public.squad_messages (squad_id, system, body)
  values (s.id, true, split_part(private.crew_person_name(uid), ' ', 1) || ' joined via invite link');
  perform private.signal_squad(s.id);
  return s.id;
end $$;

create function public.create_squad_poll(p_squad uuid, p_question text, p_options text[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.crew_require_verified(); s public.squads := private.require_squad(p_squad, uid); poll uuid;
begin
  if char_length(btrim(coalesce(p_question, ''))) not between 1 and 140 or coalesce(cardinality(p_options), 0) not between 2 and 4
     or exists (select 1 from unnest(p_options) o where char_length(btrim(coalesce(o, ''))) not between 1 and 80) then
    raise exception 'invalid_poll' using errcode = 'P0001';
  end if;
  insert into public.squad_polls (squad_id, created_by, question) values (s.id, uid, btrim(p_question)) returning id into poll;
  insert into public.squad_poll_options (poll_id, position, label) select poll, o, btrim(l) from unnest(p_options) with ordinality u(l, o);
  perform private.signal_squad(s.id);
  return poll;
end $$;

-- Returns the squad screen and marks it read.
create function public.dm_get_squad(p_squad uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); s public.squads := private.require_squad(p_squad, uid); mm public.squad_members;
  p public.squad_polls; had_unread boolean; poll jsonb;
begin
  if not private.is_verified() then raise exception 'DMs unlock after verification.' using errcode = 'P0001'; end if;
  select * into mm from public.squad_members where squad_id = s.id and user_id = uid;
  had_unread := exists (select 1 from public.squad_messages x where x.squad_id = s.id and not x.system and x.sender_id <> uid
                        and x.created_at > coalesce(mm.last_read_at, mm.joined_at));
  update public.squad_members set last_read_at = clock_timestamp() where squad_id = s.id and user_id = uid;
  if had_unread then perform private.crew_signal(uid, 'dm'); end if;
  select * into p from public.squad_polls x where x.squad_id = s.id and (x.created_by is null or not private.blocked_between(uid, x.created_by))
   order by x.created_at desc limit 1;
  if found then
    poll := jsonb_strip_nulls(jsonb_build_object(
      'id', p.id, 'by', split_part(private.crew_person_name(p.created_by), ' ', 1), 'question', p.question,
      'options', (select jsonb_agg(jsonb_build_object('id', o.id, 'label', o.label,
                    'votes', (select count(*) from public.squad_poll_votes v where v.option_id = o.id)) order by o.position)
                  from public.squad_poll_options o where o.poll_id = p.id),
      'myVote', (select option_id from public.squad_poll_votes where poll_id = p.id and user_id = uid)));
  end if;
  return jsonb_strip_nulls(jsonb_build_object(
      'linkedEvent', case when s.event_id is not null then jsonb_build_object('id', s.event_id, 'title', coalesce(s.event_title, ''),
        'whenLabel', coalesce(to_char(s.event_at at time zone 'Asia/Kolkata', 'Dy FMDD Mon'), '')) end,
      'poll', poll))
    || jsonb_build_object(
      'id', s.id, 'name', s.name, 'max', s.max_members, 'muted', mm.muted,
      'members', (select jsonb_agg(jsonb_build_object('userId', m.user_id, 'name', private.crew_person_name(m.user_id),
                    'initials', private.crew_initials(private.crew_person_name(m.user_id)), 'me', m.user_id = uid) order by (m.user_id <> uid), m.joined_at)
                  from public.squad_members m where m.squad_id = s.id),
      'messages', coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
                    'id', m.id, 'mine', coalesce(m.sender_id = uid, false),
                    'userId', case when not m.system then m.sender_id end,
                    'authorName', case when m.system then '' else private.crew_person_name(m.sender_id) end,
                    'initials', case when m.system then '' else private.crew_initials(private.crew_person_name(m.sender_id)) end,
                    'text', m.body, 'atMs', private.crew_ms(m.created_at),
                    'system', case when m.system then true end, 'seed', case when m.seed then true end)) order by m.created_at)
                  from (select * from public.squad_messages x where x.squad_id = s.id
                          and (x.sender_id is null or not private.blocked_between(uid, x.sender_id))
                        order by x.created_at desc limit 200) m), '[]'::jsonb));
end $$;

create function public.dm_send_squad_message(p_squad uuid, p_text text) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); s public.squads; body_ text := btrim(coalesce(p_text, ''));
begin
  if not private.is_verified() then raise exception 'DMs unlock after verification.' using errcode = 'P0001'; end if;
  if private.restriction(uid) = 'banned' then raise exception 'restricted' using errcode = 'P0001'; end if;
  s := private.require_squad(p_squad, uid);
  if body_ = '' then return; end if;
  if char_length(body_) > 2000 then raise exception 'too_long' using errcode = 'P0001'; end if;
  insert into public.squad_messages (squad_id, sender_id, body) values (s.id, uid, body_);
  update public.squad_members set last_read_at = clock_timestamp() where squad_id = s.id and user_id = uid;
  perform private.signal_squad(s.id);
end $$;

-- One vote per person per poll; voting again moves it.
create function public.dm_vote_squad_poll(p_squad uuid, p_poll uuid, p_option uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.crew_require_verified(); s public.squads := private.require_squad(p_squad, uid);
begin
  if not exists (select 1 from public.squad_polls p join public.squad_poll_options o on o.poll_id = p.id
                 where p.id = p_poll and p.squad_id = s.id and o.id = p_option) then
    raise exception 'Poll not found' using errcode = 'P0001';
  end if;
  insert into public.squad_poll_votes (poll_id, user_id, option_id) values (p_poll, uid, p_option)
  on conflict (poll_id, user_id) do update set option_id = excluded.option_id;
  perform private.signal_squad(s.id);
end $$;

create function public.dm_set_squad_muted(p_squad uuid, p_muted boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); s public.squads := private.require_squad(p_squad, uid);
begin
  update public.squad_members set muted = p_muted where squad_id = s.id and user_id = uid;
  perform private.crew_signal(uid, 'dm');
end $$;

create function public.dm_leave_squad(p_squad uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); s public.squads := private.require_squad(p_squad, uid);
begin
  perform 1 from public.squads where id = s.id for update;
  delete from public.squad_members where squad_id = s.id and user_id = uid;
  delete from public.squad_poll_votes v using public.squad_polls p where p.id = v.poll_id and p.squad_id = s.id and v.user_id = uid;
  delete from public.squad_invites where squad_id = s.id and created_by = uid;
  if not exists (select 1 from public.squad_members where squad_id = s.id) then
    delete from public.squads where id = s.id;
  else
    perform private.signal_squad(s.id);
  end if;
  perform private.crew_signal(uid, 'dm');
end $$;

-- ---------------------------------------------------------------------------
-- Grants. No table grants at all.
-- ---------------------------------------------------------------------------
grant execute on function
  public.dm_list_chats(), public.dm_unread_count(), public.dm_list_requests(), public.dm_accept_request(uuid), public.dm_ignore_request(uuid),
  public.dm_request_quota(), public.dm_get_chat(uuid), public.dm_open_chat(uuid), public.dm_send_message(uuid, text),
  public.dm_share_photo(uuid, uuid, uuid), public.dm_send_photo(uuid, uuid, uuid, text), public.dm_search_people(text),
  public.dm_set_read_receipts(boolean), public.dm_get_read_receipts(), public.dm_set_chat_muted(uuid, boolean), public.dm_block(uuid),
  public.create_squad(text, text, text, timestamptz), public.squad_invite(uuid), public.join_squad(text),
  public.create_squad_poll(uuid, text, text[]), public.dm_get_squad(uuid), public.dm_send_squad_message(uuid, text),
  public.dm_vote_squad_poll(uuid, uuid, uuid), public.dm_set_squad_muted(uuid, boolean), public.dm_leave_squad(uuid)
to authenticated;
