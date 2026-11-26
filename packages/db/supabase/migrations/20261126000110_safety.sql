-- Safety: reports, blocks, standing, the Campus Mod queue, ops decisions on split votes and appeals.
-- Mod cases carry the author, so no client can read them: Mods and ops get what the functions below return.

create table public.mod_cases (
  id uuid primary key default gen_random_uuid(),
  campus_id uuid not null references public.campuses (id) on delete cascade,
  target_kind text not null,
  target_id text not null,
  author_id uuid references public.users (id) on delete cascade, -- null when this domain cannot know it
  anon boolean not null default false,
  source text not null check (source in ('reports', 'ai')),
  state text not null default 'open' check (state in ('open', 'removed', 'kept', 'ops', 'closed')),
  hidden boolean not null default false,
  opened_at timestamptz not null default clock_timestamp(),
  decided_at timestamptz,
  decided_by uuid references auth.users (id) on delete set null
);
create unique index mod_cases_one_open on public.mod_cases (target_kind, target_id) where state in ('open', 'ops');
create index mod_cases_queue_idx on public.mod_cases (campus_id, opened_at) where state = 'open';
create index mod_cases_target_idx on public.mod_cases (target_kind, target_id);
alter table public.mod_cases enable row level security; -- no policies, no grants: functions only

create table public.mod_votes (
  case_id uuid not null references public.mod_cases (id) on delete cascade,
  mod_id uuid not null references public.users (id) on delete cascade,
  vote text not null check (vote in ('keep', 'remove', 'escalate')),
  at timestamptz not null default clock_timestamp(),
  primary key (case_id, mod_id)
);
alter table public.mod_votes enable row level security;

-- Shared table: which Mod case a report belongs to.
alter table public.reports add column case_id uuid references public.mod_cases (id) on delete set null;
create index reports_case_idx on public.reports (case_id);

create function private.as_uuid(p text) returns uuid
language sql immutable set search_path = '' as $$
  select case when p ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then p::uuid end
$$;

-- Who wrote a reported thing, and which campus's Mods look at it. Kinds owned by other domains return nothing.
create function private.report_target(p_kind text, p_id text) returns table (author_id uuid, campus_id uuid, anon boolean)
language sql stable security definer set search_path = '' as $$
  select p.author_id, p.author_campus_id, p.is_anon from public.posts p where p_kind = 'post' and p.id = private.as_uuid(p_id)
  union all
  select c.author_id, p.author_campus_id, private.comment_is_anon(c) from public.comments c join public.posts p on p.id = c.post_id
    where p_kind = 'comment' and c.id = private.as_uuid(p_id)
  union all
  select s.author_id, s.campus_id, false from public.stories s where p_kind = 'story' and s.id = private.as_uuid(p_id)
  union all
  select u.id, u.campus_id, false from public.users u where p_kind = 'user' and u.id = private.as_uuid(p_id)
$$;

create function private.set_under_review(p_kind text, p_id text, p_value boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_kind = 'post' then update public.posts set under_review = p_value where id = private.as_uuid(p_id);
  elsif p_kind = 'comment' then update public.comments set under_review = p_value where id = private.as_uuid(p_id);
  elsif p_kind = 'story' then update public.stories set under_review = p_value where id = private.as_uuid(p_id);
  end if;
end $$;

-- For every domain: hidden while Mods or ops decide, or removed by them (kinds without their own status).
create function private.hidden_pending_review(p_kind text, p_id text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.mod_cases c where c.target_kind = p_kind and c.target_id = p_id
    and ((c.state in ('open', 'ops') and c.hidden) or (c.state = 'removed' and p_kind not in ('post', 'comment', 'story', 'user'))))
$$;

-- Every report joins the open case for its target (or opens one). Three reports from verified students hide it.
create function private.on_report() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c public.mod_cases; t record; campus uuid; n integer;
begin
  select * into c from public.mod_cases where target_kind = new.target_kind and target_id = new.target_id and state in ('open', 'ops') for update;
  if c.id is null then
    select * into t from private.report_target(new.target_kind, new.target_id);
    campus := coalesce(t.campus_id, (select campus_id from public.users where id = new.reporter_id));
    if campus is null then return null; end if;
    insert into public.mod_cases (campus_id, target_kind, target_id, author_id, anon, source)
    values (campus, new.target_kind, new.target_id, t.author_id, coalesce(t.anon, false), 'reports')
    on conflict (target_kind, target_id) where state in ('open', 'ops') do nothing;
    select * into c from public.mod_cases where target_kind = new.target_kind and target_id = new.target_id and state in ('open', 'ops') for update;
  end if;
  update public.reports set case_id = c.id where id = new.id;
  select count(*) into n from public.reports r join public.users u on u.id = r.reporter_id
    where r.case_id = c.id and u.verified_status = 'verified' and r.reporter_id is distinct from c.author_id;
  if n >= 3 and not c.hidden then
    update public.mod_cases set hidden = true where id = c.id;
    perform private.set_under_review(c.target_kind, c.target_id, true);
  end if;
  return null;
end $$;
create trigger reports_open_case after insert on public.reports for each row execute function private.on_report();

-- Posts held by the safety check go to the Mods; one that passes after an edit leaves the queue.
create function private.on_post_hold() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'held' and tg_op = 'INSERT' then
    insert into public.mod_cases (campus_id, target_kind, target_id, author_id, anon, source)
    values (new.author_campus_id, 'post', new.id::text, new.author_id, new.is_anon, 'ai');
  elsif tg_op = 'UPDATE' then
    if old.status = 'held' and new.status = 'held' and old.body is distinct from new.body then
      -- Votes were about the old text.
      delete from public.mod_votes v using public.mod_cases c where v.case_id = c.id and c.target_kind = 'post' and c.target_id = new.id::text and c.state = 'open';
    elsif old.status = 'held' and new.status = 'live' then
      update public.mod_cases set state = 'closed', decided_at = clock_timestamp()
      where target_kind = 'post' and target_id = new.id::text and source = 'ai' and state in ('open', 'ops');
    end if;
  end if;
  return null;
end $$;
create trigger posts_hold_case after insert or update of status, body on public.posts for each row execute function private.on_post_hold();

-- ---------------------------------------------------------------------------
-- Reports and blocks
-- ---------------------------------------------------------------------------
create function public.safety_report(p_kind text, p_id text, p_reason text, p_note text default null, p_also_block boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); rid uuid; t record; p public.posts; c public.comments; s public.stories; seen boolean := true;
begin
  if p_kind is null or p_kind not in ('post', 'comment', 'note', 'story', 'user', 'dm', 'event', 'club', 'meetup', 'invite', 'gig', 'listing') then
    raise exception 'invalid_target' using errcode = 'P0001';
  end if;
  if p_reason is null or p_reason not in ('harassment', 'hate', 'naming', 'sexual', 'self_harm', 'spam', 'misinfo', 'other') then
    raise exception 'invalid_reason' using errcode = 'P0001';
  end if;
  if p_id is null or char_length(p_id) not between 1 and 100 then raise exception 'invalid_target' using errcode = 'P0001'; end if;
  select id into rid from public.reports where reporter_id = uid and target_kind = p_kind and target_id = p_id;

  if rid is null then
    -- Tea content can only be reported by someone who can see it.
    if p_kind = 'post' then
      p := private.visible_post(private.as_uuid(p_id), uid); seen := p.id is not null;
    elsif p_kind = 'comment' then
      select * into c from public.comments where id = private.as_uuid(p_id);
      seen := c.id is not null and private.comment_visible(c, uid) and (private.visible_post(c.post_id, uid)).id is not null;
    elsif p_kind = 'story' then
      select * into s from public.stories where id = private.as_uuid(p_id);
      seen := s.id is not null and private.story_visible(s, uid);
    elsif p_kind = 'user' then
      seen := exists (select 1 from public.users where id = private.as_uuid(p_id));
    end if;
    if not seen then raise exception 'not_found' using errcode = 'P0001'; end if;
    -- campus_id is the reporter's own: the reporter can read this row, so it must say nothing about the author.
    insert into public.reports (reporter_id, target_kind, target_id, reason, note, campus_id)
    values (uid, p_kind, p_id, p_reason, left(nullif(btrim(coalesce(p_note, '')), ''), 1000), private.my_campus())
    returning id into rid;
  end if;

  if coalesce(p_also_block, false) then
    select * into t from private.report_target(p_kind, p_id);
    if t.author_id is not null and t.author_id <> uid then
      if t.anon then
        insert into public.anon_blocks (blocker_id, blocked_id, target_kind, target_id) values (uid, t.author_id, p_kind, p_id) on conflict do nothing;
      else
        insert into public.blocks (blocker_id, blocked_id) values (uid, t.author_id) on conflict do nothing;
      end if;
    end if;
  end if;
  return jsonb_build_object('ok', true, 'reportId', rid, 'hiddenPendingReview', private.hidden_pending_review(p_kind, p_id));
end $$;

create function public.safety_block_user(p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  if p_user = uid or not exists (select 1 from public.users where id = p_user) then raise exception 'invalid_target' using errcode = 'P0001'; end if;
  insert into public.blocks (blocker_id, blocked_id) values (uid, p_user) on conflict do nothing;
end $$;

-- p_id is a user id, or the opaque id of an anonymous block.
create function public.safety_unblock_user(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  delete from public.blocks where blocker_id = uid and blocked_id = p_id;
  delete from public.anon_blocks where blocker_id = uid and id = p_id;
end $$;

create function public.safety_blocked_users() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  return (
    select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'initials', x.initials) order by x.at, x.id), '[]'::jsonb)
    from (
      select b.blocked_id as id, coalesce(pr.name, 'Student') as name, private.initials(coalesce(pr.name, 'Student')) as initials, b.created_at as at
      from public.blocks b left join public.profiles pr on pr.user_id = b.blocked_id where b.blocker_id = uid
      union all
      select a.id, 'Author of a reported ' || case a.target_kind when 'user' then 'profile' when 'dm' then 'message' else a.target_kind end, 'AU', a.created_at
      from public.anon_blocks a where a.blocker_id = uid
    ) x);
end $$;

create function public.safety_is_hidden(p_kind text, p_id text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user();
  return private.hidden_pending_review(p_kind, p_id);
end $$;

-- The caller's own standing. Works even for a removed account, so the app can say so.
create function public.safety_my_standing() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); n integer; r text; until timestamptz;
begin
  if uid is null then raise exception 'not_authenticated' using errcode = '28000'; end if;
  n := private.active_strikes(uid);
  r := private.restriction(uid);
  until := private.restricted_until(uid);
  return jsonb_build_object(
    'activeStrikes', n,
    'action', case when n = 0 then 'none' when n = 1 then 'warning' when n = 2 then 'mute' when n = 3 then 'ban' else 'removed' end,
    'mutedUntil', case when r = 'muted' then private.epoch_ms(until) end,
    'bannedUntil', case when r = 'banned' then private.epoch_ms(until) end,
    'removed', r = 'removed',
    'canPost', r = 'none',
    'nextExpiryAt', (select private.epoch_ms(min(expires_at)) from public.strikes where user_id = uid and revoked_at is null and expires_at > now()));
end $$;

-- ---------------------------------------------------------------------------
-- Mod queue
-- ---------------------------------------------------------------------------
create function private.require_mod() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  if not (private.is_mod() and private.is_verified() and private.restriction(uid) = 'none') then
    raise exception 'Campus Mods only' using errcode = '42501';
  end if;
  return uid;
end $$;

-- The caller's queue: their campus, open, never their own, nothing whose content is already gone.
create function private.mod_queue_cases(p_mod uuid) returns setof public.mod_cases
language sql stable security definer set search_path = '' as $$
  select c.* from public.mod_cases c
  where c.state = 'open' and c.campus_id = private.my_campus() and c.author_id is distinct from p_mod
    and not (c.target_kind = 'post' and not exists (select 1 from public.posts p where p.id = private.as_uuid(c.target_id) and p.status <> 'removed'))
    and not (c.target_kind = 'comment' and not exists (select 1 from public.comments x where x.id = private.as_uuid(c.target_id) and x.status <> 'removed'))
    and not (c.target_kind = 'story' and not exists (select 1 from public.stories x where x.id = private.as_uuid(c.target_id) and not x.removed))
$$;

create function private.reason_label(p text) returns text
language sql immutable set search_path = '' as $$
  select case p when 'harassment' then 'Harassment or bullying' when 'hate' then 'Hate' when 'naming' then 'Naming or doxxing someone'
    when 'sexual' then 'Sexual content' when 'self_harm' then 'Self-harm' when 'spam' then 'Spam' when 'misinfo' then 'Misinformation' else 'Something else' end
$$;

create function private.top_reason(p_case uuid) returns text
language sql stable security definer set search_path = '' as $$
  select reason from public.reports where case_id = p_case group by reason order by count(*) desc, min(created_at), reason limit 1
$$;

create function private.case_excerpt(c public.mod_cases) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(
    case c.target_kind
      when 'post' then (select coalesce(nullif(left(p.body, 280), ''), 'A photo or video with no caption') from public.posts p where p.id = private.as_uuid(c.target_id))
      when 'comment' then (select left(x.body, 280) from public.comments x where x.id = private.as_uuid(c.target_id))
      when 'story' then (select coalesce(left(x.caption, 280), 'A story with no caption') from public.stories x where x.id = private.as_uuid(c.target_id))
    end,
    'A reported ' || case c.target_kind when 'user' then 'profile' when 'dm' then 'message' else c.target_kind end || '.')
$$;

create function private.case_json(c public.mod_cases, p_mod uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  with r as (select count(*)::integer as n, min(created_at) as first from public.reports where case_id = c.id),
  v as (
    select count(*) filter (where vote = 'remove') as removes, count(*) filter (where vote = 'keep') as keeps,
           max(vote) filter (where mod_id = p_mod) as mine
    from public.mod_votes where case_id = c.id
  )
  select jsonb_strip_nulls(jsonb_build_object('myVote', v.mine)) || jsonb_build_object(
    'id', c.id,
    'headline', case when c.source = 'ai' then 'AI hold · naming someone'
      else case private.top_reason(c.id) when 'harassment' then 'Harassment' when 'hate' then 'Hate' when 'naming' then 'Naming someone'
             when 'sexual' then 'Sexual content' when 'self_harm' then 'Self-harm' when 'spam' then 'Spam' when 'misinfo' then 'Misinformation' else 'Reported' end
           || ' · ' || r.n || case when r.n = 1 then ' report' else ' reports' end end,
    'reportCount', r.n,
    'reportedAt', private.epoch_ms(case when c.source = 'ai' then c.opened_at else coalesce(r.first, c.opened_at) end),
    'excerpt', private.case_excerpt(c),
    'targetKind', c.target_kind,
    'authorLabel', case when c.anon then 'Anonymous' else 'A student' end,
    'source', c.source,
    'votesSoFar', jsonb_build_object('remove', v.removes, 'keep', v.keeps),
    'notLiveYet', false)
  from r, v
$$;

create function public.safety_mod_status() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user(); m boolean;
begin
  m := private.is_mod() and private.is_verified() and private.restriction(uid) = 'none';
  return jsonb_build_object('isMod', m, 'waiting', case when m then (select count(*) from private.mod_queue_cases(uid)) else 0 end);
end $$;

create function public.safety_mod_queue() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_mod(); items jsonb; oldest bigint;
begin
  select coalesce(jsonb_agg(j order by (j ->> 'reportedAt')::bigint, j ->> 'id'), '[]'::jsonb), min((j ->> 'reportedAt')::bigint)
    into items, oldest
  from (select private.case_json(c, uid) as j from private.mod_queue_cases(uid) c) q;
  return jsonb_build_object(
    'waiting', jsonb_array_length(items),
    'oldestMinutes', case when oldest is not null then greatest(0, round((private.epoch_ms(now()) - oldest) / 60000.0))::integer end,
    'modsOn', (select count(*) from public.campus_mods where campus_id = private.my_campus()),
    'items', items);
end $$;

create function public.safety_mod_case(p_case uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_mod(); c public.mod_cases; idx integer; total integer; item jsonb; mins integer; topic text; top text;
begin
  select * into c from private.mod_queue_cases(uid) q where q.id = p_case;
  if c.id is null then raise exception 'Not found' using errcode = 'P0001'; end if;
  with q as (
    select (j ->> 'id')::uuid as id, row_number() over (order by (j ->> 'reportedAt')::bigint, j ->> 'id') as pos, count(*) over () as n, j
    from (select private.case_json(x, uid) as j from private.mod_queue_cases(uid) x) s
  )
  select q.pos, q.n, q.j into idx, total, item from q where q.id = p_case;
  mins := greatest(0, round((private.epoch_ms(now()) - (item ->> 'reportedAt')::bigint) / 60000.0))::integer;
  if c.target_kind = 'post' then select p.topic into topic from public.posts p where p.id = private.as_uuid(c.target_id); end if;
  top := case when c.source = 'ai' then 'naming' else private.top_reason(c.id) end;
  return item || jsonb_strip_nulls(jsonb_build_object('rule',
      case top when 'hate' then jsonb_build_object('n', '01', 'text', 'No hate. Not for anyone, not as a joke.')
               when 'naming' then jsonb_build_object('n', '02', 'text', 'Anonymous posts may not name or point at a real student who isn’t a public figure on campus.')
               when 'harassment' then jsonb_build_object('n', '03', 'text', 'No harassment, in posts or in DMs.') end))
    || jsonb_build_object(
      'position', jsonb_build_object('index', idx, 'total', total),
      'reasons', (select coalesce(jsonb_agg(jsonb_build_object('reason', reason, 'label', private.reason_label(reason), 'count', n) order by n desc, reason), '[]'::jsonb)
                  from (select reason, count(*) as n from public.reports where case_id = c.id group by reason) t),
      'context', concat_ws(' · ', case when mins < 60 then mins || 'm' when mins < 1440 then mins / 60 || 'h' else mins / 1440 || 'd' end,
        case when topic is not null then '#' || topic else initcap(c.target_kind) end, 'as students see it'));
end $$;

-- Apply a final decision to a case (Mods or ops).
create function private.settle_case(p_case uuid, p_remove boolean, p_by uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.mod_cases; top text; rule smallint;
begin
  update public.mod_cases set state = case when p_remove then 'removed' else 'kept' end, hidden = false, decided_at = clock_timestamp(), decided_by = p_by
  where id = p_case returning * into c;
  perform private.set_under_review(c.target_kind, c.target_id, false);
  if not p_remove then
    if c.target_kind = 'post' then update public.posts set status = 'live', hold_rule = null where id = private.as_uuid(c.target_id) and status = 'held'; end if;
    return;
  end if;
  if c.target_kind = 'post' then update public.posts set status = 'removed' where id = private.as_uuid(c.target_id);
  elsif c.target_kind = 'comment' then update public.comments set status = 'removed' where id = private.as_uuid(c.target_id);
  elsif c.target_kind = 'story' then update public.stories set removed = true where id = private.as_uuid(c.target_id);
  end if;
  if c.author_id is null then return; end if;
  top := case when c.source = 'ai' then 'naming' else coalesce(private.top_reason(c.id), 'other') end;
  rule := case top when 'hate' then 1 when 'naming' then 2 when 'harassment' then 3 end;
  insert into public.strikes (user_id, rule, reason, source_kind, source_id, created_at)
  values (c.author_id, rule, top, c.target_kind, c.target_id, clock_timestamp());
end $$;

-- Two matching votes decide; a split or an "escalate" goes to ops. One vote per Mod, never on their own content.
create function public.safety_mod_vote(p_case uuid, p_vote text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_mod(); c public.mod_cases; votes text[];
begin
  if p_vote is null or p_vote not in ('keep', 'remove', 'escalate') then raise exception 'invalid_vote' using errcode = 'P0001'; end if;
  select * into c from public.mod_cases where id = p_case for update;
  if c.id is null or not exists (select 1 from private.mod_queue_cases(uid) q where q.id = p_case) then
    raise exception 'Not found' using errcode = 'P0001';
  end if;
  insert into public.mod_votes (case_id, mod_id, vote) values (p_case, uid, p_vote) on conflict do nothing;
  select array_agg(vote order by at, mod_id) into votes from public.mod_votes where case_id = p_case;

  if votes[1] = 'escalate' or votes[2] = 'escalate' then
    update public.mod_cases set state = 'ops', hidden = true where id = p_case;
    perform private.set_under_review(c.target_kind, c.target_id, true);
    perform private.audit('mod.escalate', 'mod_case', p_case::text);
    return jsonb_build_object('outcome', 'escalated', 'title', 'Escalated to ops', 'body', 'Stays hidden until ops decides. Thanks for flagging.');
  end if;
  if cardinality(votes) < 2 then
    return jsonb_build_object('outcome', 'pending', 'title', 'Vote recorded', 'body', 'Waiting for a second Mod. Two matching votes decide; a split goes to Bunk3d ops.');
  end if;
  if votes[1] <> votes[2] then
    update public.mod_cases set state = 'ops' where id = p_case;
    perform private.audit('mod.split', 'mod_case', p_case::text);
    return jsonb_build_object('outcome', 'escalated', 'title', 'Split vote (1 remove, 1 keep)', 'body', 'Sent to Bunk3d ops for a final call within 24 hours.');
  end if;
  perform private.settle_case(p_case, votes[1] = 'remove', uid);
  perform private.audit('mod.' || votes[1], 'mod_case', p_case::text);
  if votes[1] = 'remove' then
    return jsonb_build_object('outcome', 'removed', 'title', 'Removed — 2 of 2 Mods agreed', 'body', 'Author gets a strike and can appeal once to ops. The post disappears for everyone.');
  end if;
  return jsonb_build_object('outcome', 'kept', 'title', 'Kept — 2 of 2 Mods agreed', 'body', 'The post stays up and the reports are closed.');
end $$;

-- ---------------------------------------------------------------------------
-- Ops: split / escalated cases and appeals. Neither list names the author.
-- ---------------------------------------------------------------------------
create function private.require_ops() returns uuid
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_ops() then raise exception 'forbidden' using errcode = '42501'; end if;
  return (select auth.uid());
end $$;

create function public.safety_ops_cases()
returns table (case_id uuid, campus_id uuid, target_kind text, source text, excerpt text, reports integer, removes integer, keeps integer, escalates integer, opened_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_ops();
  return query
    select c.id, c.campus_id, c.target_kind, c.source, private.case_excerpt(c),
      (select count(*)::integer from public.reports r where r.case_id = c.id),
      (select count(*)::integer from public.mod_votes v where v.case_id = c.id and v.vote = 'remove'),
      (select count(*)::integer from public.mod_votes v where v.case_id = c.id and v.vote = 'keep'),
      (select count(*)::integer from public.mod_votes v where v.case_id = c.id and v.vote = 'escalate'),
      c.opened_at
    from public.mod_cases c where c.state = 'ops' order by c.opened_at;
end $$;

create function public.safety_ops_decide_case(p_case uuid, p_remove boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_ops();
begin
  if p_remove is null then raise exception 'invalid_vote' using errcode = 'P0001'; end if;
  perform 1 from public.mod_cases where id = p_case and state = 'ops' and author_id is distinct from uid for update;
  if not found then raise exception 'not_pending' using errcode = 'P0001'; end if;
  perform private.settle_case(p_case, p_remove, uid);
  perform private.audit(case when p_remove then 'ops.remove' else 'ops.keep' end, 'mod_case', p_case::text);
end $$;

create function public.safety_ops_appeals()
returns table (appeal_id uuid, target_kind text, target_id text, rule text, excerpt text, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_ops();
  return query
    select a.id, s.source_kind, s.source_id, s.reason,
      case s.source_kind
        when 'post' then (select left(p.body, 280) from public.posts p where p.id = private.as_uuid(s.source_id))
        when 'comment' then (select left(x.body, 280) from public.comments x where x.id = private.as_uuid(s.source_id))
        when 'story' then (select left(x.caption, 280) from public.stories x where x.id = private.as_uuid(s.source_id))
      end,
      a.created_at
    from public.appeals a join public.strikes s on s.id = a.strike_id where a.status = 'pending' order by a.created_at;
end $$;

-- Restoring revokes the strike and brings the content back.
create function public.safety_ops_decide_appeal(p_appeal uuid, p_restore boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_ops(); a public.appeals; s public.strikes;
begin
  if p_restore is null then raise exception 'invalid_vote' using errcode = 'P0001'; end if;
  update public.appeals set status = case when p_restore then 'restored' else 'upheld' end, decided_at = now(), decided_by = uid
  where id = p_appeal and status = 'pending' and user_id <> uid returning * into a;
  if a.id is null then raise exception 'not_pending' using errcode = 'P0001'; end if;
  if p_restore then
    update public.strikes set revoked_at = now() where id = a.strike_id returning * into s;
    if s.source_kind = 'post' then update public.posts set status = 'live', hold_rule = null, under_review = false where id = private.as_uuid(s.source_id);
    elsif s.source_kind = 'comment' then update public.comments set status = 'live', under_review = false where id = private.as_uuid(s.source_id);
    elsif s.source_kind = 'story' then update public.stories set removed = false, under_review = false where id = private.as_uuid(s.source_id);
    end if;
    update public.mod_cases set state = 'kept', hidden = false where target_kind = s.source_kind and target_id = s.source_id and state = 'removed';
  end if;
  perform private.audit(case when p_restore then 'appeal.restore' else 'appeal.uphold' end, 'appeal', p_appeal::text);
end $$;

-- hidden_pending_review is for other domains' policies, which run as the signed-in user.
grant execute on function private.hidden_pending_review(text, text) to authenticated;
grant execute on function
  public.safety_report(text, text, text, text, boolean), public.safety_block_user(uuid), public.safety_unblock_user(uuid), public.safety_blocked_users(),
  public.safety_is_hidden(text, text), public.safety_my_standing(), public.safety_mod_status(), public.safety_mod_queue(), public.safety_mod_case(uuid),
  public.safety_mod_vote(uuid, text), public.safety_ops_cases(), public.safety_ops_decide_case(uuid, boolean), public.safety_ops_appeals(),
  public.safety_ops_decide_appeal(uuid, boolean)
to authenticated;
