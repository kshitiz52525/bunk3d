-- Shared pieces the domain migrations build on: strikes and restrictions, blocks, reports, campus mods,
-- and the money functions (all amounts are integer paise; rounding is to the paise at each step).

create table public.strikes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users (id) on delete cascade,
  rule smallint check (rule between 1 and 5),
  reason text not null,
  source_kind text,
  source_id text,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '90 days',
  appealed_at timestamptz,
  revoked_at timestamptz
);
create index strikes_user_idx on public.strikes (user_id, expires_at);
alter table public.strikes enable row level security;
create policy strikes_read_own on public.strikes for select to authenticated using (user_id = (select auth.uid()));
create policy strikes_ops_read on public.strikes for select to authenticated using (private.is_ops());
grant select on public.strikes to authenticated;

create table public.blocks (
  blocker_id uuid not null references public.users (id) on delete cascade,
  blocked_id uuid not null references public.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
create index blocks_blocked_idx on public.blocks (blocked_id);
alter table public.blocks enable row level security;
-- You see only the people you blocked. Nobody can find out who blocked them. Writes go through safety functions.
create policy blocks_read_own on public.blocks for select to authenticated using (blocker_id = (select auth.uid()));
grant select on public.blocks to authenticated;

create table public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.users (id) on delete cascade,
  target_kind text not null check (target_kind in ('post', 'comment', 'note', 'story', 'user', 'dm', 'event', 'club', 'meetup', 'invite', 'gig', 'listing')),
  target_id text not null,
  reason text not null,
  note text check (char_length(note) <= 1000),
  campus_id uuid references public.campuses (id),
  created_at timestamptz not null default now(),
  unique (reporter_id, target_kind, target_id)
);
create index reports_target_idx on public.reports (target_kind, target_id);
alter table public.reports enable row level security;
-- The reported person never learns who reported: reporters see their own reports, ops see all.
create policy reports_read_own on public.reports for select to authenticated using (reporter_id = (select auth.uid()));
create policy reports_ops_read on public.reports for select to authenticated using (private.is_ops());
grant select on public.reports to authenticated;

create table public.campus_mods (
  user_id uuid primary key references public.users (id) on delete cascade,
  campus_id uuid not null references public.campuses (id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.campus_mods enable row level security;
create policy campus_mods_read_own on public.campus_mods for select to authenticated using (user_id = (select auth.uid()));
grant select on public.campus_mods to authenticated;

-- ---------------------------------------------------------------------------
-- Standing. Active strikes: 1 warning, 2 = 24h mute, 3 = 7-day ban, 4 = removed. Strikes expire after 90 days.
-- ---------------------------------------------------------------------------
create function private.active_strikes(uid uuid) returns integer
language sql stable security definer set search_path = '' as $$
  select count(*)::integer from public.strikes where user_id = uid and revoked_at is null and expires_at > now()
$$;

-- 'none' | 'muted' | 'banned' | 'removed', measured from the latest active strike.
create function private.restriction(uid uuid) returns text
language sql stable security definer set search_path = '' as $$
  with a as (select count(*) as n, max(created_at) as last from public.strikes where user_id = uid and revoked_at is null and expires_at > now())
  select case
    when n >= 4 then 'removed'
    when n = 3 and last > now() - interval '7 days' then 'banned'
    when n = 2 and last > now() - interval '24 hours' then 'muted'
    else 'none' end
  from a
$$;

-- Posting, commenting, voting, DMs and uploads need a verified student with no active restriction.
create function private.can_post() returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_verified() and private.restriction((select auth.uid())) = 'none'
$$;

create function private.require_user() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null or not exists (select 1 from public.users where id = uid) then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if private.restriction(uid) = 'removed' then raise exception 'account_removed' using errcode = 'P0001'; end if;
  return uid;
end $$;

-- Raises 'verify_required' (not verified yet) or 'restricted' (muted or banned).
create function private.require_poster() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  if not private.is_verified() then raise exception 'verify_required' using errcode = 'P0001'; end if;
  if private.restriction(uid) <> 'none' then raise exception 'restricted' using errcode = 'P0001'; end if;
  return uid;
end $$;

create function private.blocked_between(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.blocks where (blocker_id = a and blocked_id = b) or (blocker_id = b and blocked_id = a))
$$;

create function private.my_wave() returns integer
language sql stable security definer set search_path = '' as $$
  select coalesce((select c.wave::integer from public.users u join public.campuses c on c.id = u.campus_id where u.id = (select auth.uid())), 1)
$$;

create function private.is_mod() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.campus_mods where user_id = (select auth.uid()) and campus_id = private.my_campus())
$$;

-- ---------------------------------------------------------------------------
-- Money (HANDOFF section 4). p_kind: 'paid' | 'club' | 'referral' | 'volunteer'.
-- Student fee comes out of gig pay; 18% GST is charged on the fee, never on the pay. Cap Rs 1,000 before GST.
-- First Rs 1,000 ever earned is fee free. 3% after Rs 25,000 lifetime. Club gigs 2.5%.
-- ---------------------------------------------------------------------------
create function private.take_home(p_pay bigint, p_kind text, p_lifetime bigint)
returns table (fee_rate_bp integer, waived_paise bigint, fee_paise bigint, gst_paise bigint, take_home_paise bigint)
language plpgsql immutable set search_path = '' as $$
declare r integer; w bigint; f bigint; g bigint;
begin
  if p_pay is null or p_pay < 0 or p_lifetime is null or p_lifetime < 0 then raise exception 'invalid_amount' using errcode = 'P0001'; end if;
  if p_kind not in ('paid', 'club', 'referral', 'volunteer') then raise exception 'invalid_kind' using errcode = 'P0001'; end if;
  r := case when p_kind in ('referral', 'volunteer') then 0 when p_kind = 'club' then 250 when p_lifetime >= 2500000 then 300 else 500 end;
  w := case when r = 0 then 0 else least(p_pay, greatest(0, 100000 - p_lifetime)) end;
  f := least(round((p_pay - w) * r / 10000.0)::bigint, 100000);
  g := round(f * 1800 / 10000.0)::bigint;
  return query select r, w, f, g, p_pay - f - g;
end $$;

-- Ticket price + 5% platform fee + 18% GST on that platform fee.
create function private.price_ticket(p_price bigint, p_qty integer)
returns table (subtotal_paise bigint, platform_fee_paise bigint, gst_paise bigint, total_paise bigint)
language plpgsql immutable set search_path = '' as $$
declare s bigint; f bigint; g bigint;
begin
  if p_price is null or p_price < 0 or p_qty is null or p_qty < 1 then raise exception 'invalid_amount' using errcode = 'P0001'; end if;
  s := p_price * p_qty;
  f := round(s * 500 / 10000.0)::bigint;
  g := round(f * 1800 / 10000.0)::bigint;
  return query select s, f, g, s + f + g;
end $$;

-- Helpers that policies call run as the signed-in user; the rest are called from security definer functions only.
grant execute on function private.can_post(), private.is_mod(), private.my_wave(), private.blocked_between(uuid, uuid) to authenticated;
