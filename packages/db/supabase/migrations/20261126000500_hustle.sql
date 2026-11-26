-- The Hustle (wave 3): brands, gigs, applications, work, reviews, disputes, earnings, payouts, TDS, GST invoices,
-- the double-entry money ledger, Swap listings and the portfolio switch. HANDOFF sections 4 and 6 are binding.
-- All money is integer paise, computed here. Clients never write tables and never send an amount that is trusted
-- (the only amount a student sends is how much of their own Payable balance to withdraw, and it is checked).
-- Time rules (3-day auto-approve, 7-day hold, escrow release) are applied before every read, and
-- public.hustle_earnings_tick() lets a scheduled job apply them for everyone.

-- ---------------------------------------------------------------------------
-- Publishers and gigs
-- ---------------------------------------------------------------------------
create table public.brands (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 2 and 120),
  short text not null check (char_length(short) between 1 and 6),
  label text not null default 'brand',
  verified boolean not null default false,
  seed boolean not null default false,
  created_at timestamptz not null default now()
);
alter table public.brands enable row level security;

create table public.gigs (
  id uuid primary key default gen_random_uuid(),
  brand_id uuid references public.brands (id),
  club_id uuid references public.clubs (id),
  payer_name text not null,
  payer_short text not null check (char_length(payer_short) between 1 and 6),
  payer_label text not null,
  payer_verified boolean not null default false,
  tag text check (tag in ('featured', 'club', 'referral', 'remote')),
  cat text not null check (cat in ('campus', 'remote', 'brand')),
  title text not null check (char_length(title) between 3 and 160),
  chips text[] not null default '{}',
  due_at timestamptz,
  pay_paise bigint not null check (pay_paise between 0 and 1000000000),
  pay_unit text,
  kind text not null check (kind in ('paid', 'club', 'referral', 'volunteer')),
  slots_total integer check (slots_total > 0),
  sponsored boolean not null default false,
  deliverables text[] not null default '{}',
  paid_when text not null default 'Approved, then payable after the 7-day hold',
  claimed_facts jsonb not null default '[]'::jsonb, -- [{label, value}] the payer's own numbers, shown as "claimed"
  scope_note text,
  milestones text[] not null check (cardinality(milestones) between 1 and 20),
  reviewer_name text not null,
  reviewer_role text not null,
  brief_files jsonb not null default '[]'::jsonb,
  availability_question text,
  status text not null default 'draft' check (status in ('draft', 'open', 'closed')),
  seed boolean not null default false,
  created_at timestamptz not null default now(),
  check ((brand_id is null) <> (club_id is null))
);
create index gigs_open_idx on public.gigs (status, created_at desc);
create index gigs_brand_idx on public.gigs (brand_id);
create index gigs_club_idx on public.gigs (club_id);
alter table public.gigs enable row level security;

create table public.gig_campuses (
  gig_id uuid not null references public.gigs (id) on delete cascade,
  campus_id uuid not null references public.campuses (id) on delete cascade,
  primary key (gig_id, campus_id)
);
create index gig_campuses_campus_idx on public.gig_campuses (campus_id);
alter table public.gig_campuses enable row level security;

create table public.saved_gigs (
  user_id uuid not null references public.users (id) on delete cascade,
  gig_id uuid not null references public.gigs (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, gig_id)
);
alter table public.saved_gigs enable row level security;

-- ---------------------------------------------------------------------------
-- Applications (one row is also the student's "work": its id is the contract's workId)
-- ---------------------------------------------------------------------------
create table public.applications (
  id uuid primary key default gen_random_uuid(),
  gig_id uuid not null references public.gigs (id),
  student_id uuid not null references public.users (id) on delete cascade,
  status text not null default 'applied'
    check (status in ('applied', 'shortlisted', 'in_progress', 'in_review', 'changes_asked', 'rejected', 'in_dispute', 'approved', 'paid', 'declined')),
  pitch text not null default '' check (char_length(pitch) <= 1000),
  portfolio_ids text[] not null default '{}',
  availability text not null check (availability in ('yes', 'part')),
  -- locked at apply, never recomputed
  scope_text text not null,
  scope_accepted_at timestamptz not null,
  kind text not null,
  pay_paise bigint not null,
  fee_rate_bp integer not null,
  waived_paise bigint not null,
  fee_paise bigint not null,
  gst_paise bigint not null,
  take_home_paise bigint not null,
  applied_at timestamptz not null default now(),
  selected_at timestamptz,
  submitted_at timestamptz,
  revisions_used smallint not null default 0 check (revisions_used between 0 and 2),
  change_request text,
  rejection_reason text,
  rejected_at timestamptz,
  paid_at timestamptz,
  unique (gig_id, student_id),
  check (take_home_paise = pay_paise - fee_paise - gst_paise)
);
create index applications_student_idx on public.applications (student_id, status);
create index applications_review_idx on public.applications (submitted_at) where status = 'in_review';
alter table public.applications enable row level security;

create table public.work_milestones (
  application_id uuid not null references public.applications (id) on delete cascade,
  idx smallint not null check (idx >= 0),
  label text not null,
  done boolean not null default false,
  primary key (application_id, idx)
);
alter table public.work_milestones enable row level security;

create table public.proofs (
  application_id uuid primary key references public.applications (id) on delete cascade,
  note text not null default '' check (char_length(note) <= 4000),
  files jsonb not null default '[]'::jsonb, -- [{name, sizeLabel}]
  updated_at timestamptz not null default now()
);
alter table public.proofs enable row level security;

create table public.reviews (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.applications (id) on delete cascade,
  reviewer_id uuid references auth.users (id) on delete set null,
  action text not null check (action in ('approve', 'changes', 'reject', 'auto_approve')),
  note text check (char_length(note) <= 2000),
  created_at timestamptz not null default now()
);
create index reviews_app_idx on public.reviews (application_id);
alter table public.reviews enable row level security;

create table public.disputes (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  application_id uuid not null unique references public.applications (id) on delete cascade,
  student_id uuid not null references public.users (id) on delete cascade,
  amount_paise bigint not null check (amount_paise >= 0),
  rejection_reason text not null,
  rejected_at timestamptz not null,
  statement text not null default '' check (char_length(statement) <= 4000),
  attachments text[] not null default '{}',
  opened_at timestamptz not null default now(),
  evidence_sent_at timestamptz,
  decided_at timestamptz,
  decided_by uuid references auth.users (id) on delete set null,
  awarded_paise bigint check (awarded_paise >= 0 and awarded_paise <= amount_paise),
  decision_note text
);
alter table public.disputes enable row level security;

-- ---------------------------------------------------------------------------
-- Earnings, payouts, TDS
-- ---------------------------------------------------------------------------
create table public.earnings (
  id uuid primary key default gen_random_uuid(),
  ref text not null unique,
  student_id uuid not null references public.users (id) on delete cascade,
  application_id uuid unique references public.applications (id) on delete cascade,
  gig_id uuid not null references public.gigs (id),
  title text not null,
  payer_name text not null,
  kind text not null check (kind in ('paid', 'club', 'referral', 'volunteer')),
  stage text not null default 'pending' check (stage in ('estimated', 'pending', 'approved', 'payable', 'processing', 'paid')),
  gross_paise bigint not null check (gross_paise > 0),
  fee_rate_bp integer not null,
  fee_paise bigint not null check (fee_paise >= 0),
  gst_paise bigint not null check (gst_paise >= 0),
  tds_paise bigint not null default 0 check (tds_paise >= 0),
  net_paise bigint not null check (net_paise >= 0),
  withdrawn_paise bigint not null default 0,
  fee_locked_at timestamptz not null,
  estimated_at timestamptz not null,
  pending_at timestamptz not null,
  hold_ends_at timestamptz not null,
  approved_at timestamptz,
  payable_at timestamptz,
  processing_at timestamptz,
  paid_at timestamptz,
  release_txn uuid, -- the ledger transaction that moved this from escrow to the student
  seed boolean not null default false,
  check (net_paise = gross_paise - fee_paise - gst_paise - tds_paise),
  check (withdrawn_paise between 0 and net_paise)
);
create index earnings_student_idx on public.earnings (student_id, stage);
create index earnings_gig_idx on public.earnings (gig_id);
alter table public.earnings enable row level security;

-- PAN itself lives encrypted in private.pan_vault; only the mask is here.
create table public.payout_methods (
  user_id uuid primary key references public.users (id) on delete cascade,
  pan_masked text,
  pan_name_verified_at timestamptz,
  upi_id text,
  upi_verified_at timestamptz,
  penny_ref text,
  penny_window_started timestamptz,
  penny_sends integer not null default 0,
  consent_at timestamptz,
  updated_at timestamptz not null default now()
);
alter table public.payout_methods enable row level security;

create table private.pan_vault (
  user_id uuid primary key references public.users (id) on delete cascade,
  pan_enc bytea not null,
  updated_at timestamptz not null default now()
);

-- The encryption key is held by Supabase Vault, apart from the data.
do $$
begin
  if not exists (select 1 from vault.secrets where name = 'hustle_pan_key') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'hustle_pan_key', 'Encrypts student PAN numbers');
  end if;
end $$;

create table public.withdrawals (
  id uuid primary key default gen_random_uuid(),
  ref text not null unique,
  student_id uuid not null references public.users (id) on delete cascade,
  idempotency_key text not null check (char_length(idempotency_key) between 8 and 100),
  amount_paise bigint not null check (amount_paise > 0),
  fee_paise bigint not null check (fee_paise >= 0),
  receive_paise bigint not null check (receive_paise > 0),
  speed text not null check (speed in ('standard', 'instant')),
  upi_id text not null,
  status text not null default 'processing' check (status in ('processing', 'paid', 'returned')),
  created_at timestamptz not null default now(),
  expected_at timestamptz not null,
  sent_at timestamptz,
  settled_at timestamptz,
  provider_ref text,
  note text,
  unique (student_id, idempotency_key),
  check (receive_paise = amount_paise - fee_paise)
);
create index withdrawals_student_idx on public.withdrawals (student_id, created_at desc);
alter table public.withdrawals enable row level security;

create table public.withdrawal_allocations (
  withdrawal_id uuid not null references public.withdrawals (id) on delete cascade,
  earning_id uuid not null references public.earnings (id) on delete cascade,
  paise bigint not null check (paise > 0),
  primary key (withdrawal_id, earning_id)
);
create index withdrawal_alloc_earning_idx on public.withdrawal_allocations (earning_id);
alter table public.withdrawal_allocations enable row level security;

-- TDS 194-O. Rate and threshold are statutory parameters pending CA confirmation: 0.1% above Rs 5,00,000 a year.
create table public.tds_entries (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.users (id) on delete cascade,
  earning_id uuid not null references public.earnings (id) on delete cascade,
  fy text not null,
  gross_paise bigint not null, -- negative on a reversal
  tds_paise bigint not null,
  created_at timestamptz not null default now(),
  certificate_issued_at timestamptz
);
create index tds_student_idx on public.tds_entries (student_id, fy);
alter table public.tds_entries enable row level security;

-- ---------------------------------------------------------------------------
-- Money ledger (double entry, append only) and GST invoices. No foreign keys: financial records outlive accounts.
-- ---------------------------------------------------------------------------
create table public.ledger_entries (
  id bigint generated always as identity primary key,
  txn_id uuid not null,
  at timestamptz not null default now(),
  memo text not null,
  account text not null check (account in ('escrow', 'student_payable', 'club_balance', 'fee_revenue', 'gst_payable', 'instant_fee', 'ticket_sales', 'bank', 'tds_payable')),
  owner_id text,
  debit_paise bigint not null default 0 check (debit_paise >= 0),
  credit_paise bigint not null default 0 check (credit_paise >= 0),
  reverses uuid,
  check ((debit_paise > 0) <> (credit_paise > 0))
);
create index ledger_txn_idx on public.ledger_entries (txn_id);
create index ledger_account_idx on public.ledger_entries (account, owner_id);
alter table public.ledger_entries enable row level security;

create function private.ledger_check_balance() returns trigger
language plpgsql set search_path = '' as $$
begin
  if exists (
    select 1 from (select txn_id, count(*) as n, sum(debit_paise) as d, sum(credit_paise) as c from new_rows group by txn_id) x
    where x.d <> x.c or x.n < 2 or (select count(*) from public.ledger_entries l where l.txn_id = x.txn_id) <> x.n
  ) then raise exception 'ledger_unbalanced' using errcode = 'P0001'; end if;
  return null;
end $$;
create trigger ledger_balanced after insert on public.ledger_entries
  referencing new table as new_rows for each statement execute function private.ledger_check_balance();

create function private.ledger_block_change() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'ledger is append only' using errcode = '42501';
end $$;
create trigger ledger_no_update before update or delete on public.ledger_entries for each row execute function private.ledger_block_change();
create trigger ledger_no_truncate before truncate on public.ledger_entries for each statement execute function private.ledger_block_change();

create table public.gst_invoices (
  id uuid primary key default gen_random_uuid(),
  number text not null unique,
  kind text not null check (kind in ('student_fee', 'instant_fee', 'ticket_platform_fee', 'brand_fee', 'plan')),
  student_id uuid,
  earning_id uuid,
  withdrawal_id uuid,
  taxable_paise bigint not null check (taxable_paise > 0),
  gst_paise bigint not null check (gst_paise >= 0),
  total_paise bigint not null,
  credit_note_for uuid references public.gst_invoices (id),
  issued_at timestamptz not null default now(),
  check (total_paise = taxable_paise + gst_paise)
);
create index gst_invoices_student_idx on public.gst_invoices (student_id);
alter table public.gst_invoices enable row level security;
create trigger gst_invoices_no_change before update or delete on public.gst_invoices for each row execute function private.ledger_block_change();

-- Gapless numbering (a sequence would leave gaps on rollback).
create table private.counters (name text primary key, value bigint not null);

-- ---------------------------------------------------------------------------
-- Swap and portfolio
-- ---------------------------------------------------------------------------
create table public.listings (
  id uuid primary key default gen_random_uuid(),
  campus_id uuid not null references public.campuses (id) on delete cascade,
  seller_id uuid not null references public.users (id) on delete cascade,
  title text not null check (char_length(title) between 3 and 100),
  price_paise bigint not null check (price_paise between 0 and 100000000),
  negotiable boolean not null default false,
  condition text not null check (condition in ('New', 'Like new', 'Good', 'Used', 'Notes')),
  category text not null check (category in ('Books', 'Gear', 'Rides', 'Hostel')),
  description text not null default '' check (char_length(description) <= 1000),
  photo_count smallint not null default 0 check (photo_count between 0 and 5),
  sold_at timestamptz,
  removed_at timestamptz, -- set by moderation
  seed boolean not null default false,
  created_at timestamptz not null default now()
);
create index listings_campus_idx on public.listings (campus_id, created_at desc);
create index listings_seller_idx on public.listings (seller_id);
alter table public.listings enable row level security;

create table public.portfolio_settings (
  user_id uuid primary key references public.users (id) on delete cascade,
  public_link boolean not null default false
);
alter table public.portfolio_settings enable row level security;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
create function private.hustle_open() returns boolean
language sql stable security definer set search_path = '' as $$
  select private.my_wave() >= 3
$$;

-- Signed-in student on a campus at wave 3 or later. The Hustle does not exist below that.
create function private.require_hustle() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_user();
begin
  if private.my_wave() < 3 then raise exception 'wave_locked' using errcode = 'P0001'; end if;
  return uid;
end $$;

create function private.is_finance() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.staff_role() in ('finance', 'finance_approver', 'ops', 'ops_lead'), false)
$$;

-- The gig's publisher: brand staff of its brand, or club staff / the joined club lead of its club.
create function private.is_gig_publisher(p_gig uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.gigs g
    where g.id = p_gig and (
      exists (select 1 from public.staff_members s where s.user_id = (select auth.uid()) and s.active and (
        (g.brand_id is not null and s.brand_id = g.brand_id and s.role in ('brand_owner', 'brand_member')) or
        (g.club_id is not null and s.club_id = g.club_id and s.role in ('club_lead', 'club_coordinator'))))
      or exists (select 1 from public.club_members m where g.club_id is not null and m.club_id = g.club_id
                 and m.user_id = (select auth.uid()) and m.role = 'lead' and m.state = 'joined')))
$$;

create function private.can_see_gig(p_gig uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_ops() or private.is_gig_publisher(p_gig) or (private.hustle_open() and (
    exists (select 1 from public.applications a where a.gig_id = p_gig and a.student_id = (select auth.uid()))
    or exists (select 1 from public.gigs g join public.gig_campuses c on c.gig_id = g.id
               where g.id = p_gig and g.status = 'open' and c.campus_id = private.my_campus())))
$$;

create function private.can_see_application(p_app uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.applications a where a.id = p_app and (
    (a.student_id = (select auth.uid()) and private.hustle_open()) or private.is_gig_publisher(a.gig_id) or private.is_ops()))
$$;

-- Gross of everything payers have approved for this student. Drives the first Rs 1,000 and Rs 25,000 rules.
-- (A Crew migration may have created a stub with this signature; this is the real one.)
create or replace function private.lifetime_earned(uid uuid) returns bigint
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(e.gross_paise), 0)::bigint from public.earnings e where e.student_id = uid
$$;

create function private.hustle_ms(ts timestamptz) returns bigint
language sql immutable set search_path = '' as $$
  select round(extract(epoch from ts) * 1000)::bigint
$$;

create function private.rupees(p bigint) returns text
language sql immutable set search_path = '' as $$
  -- Indian grouping: 2500000 -> "₹25,000"
  select '₹' || case when length((p / 100)::text) <= 3 then (p / 100)::text else
      reverse(regexp_replace(reverse(left((p / 100)::text, -3)), '(\d\d)(?=\d)', '\1,', 'g')) || ',' || right((p / 100)::text, 3) end
    || case when p % 100 <> 0 then '.' || lpad((p % 100)::text, 2, '0') else '' end
$$;

create function private.day_month(ts timestamptz) returns text
language sql stable set search_path = '' as $$ select to_char(ts at time zone 'Asia/Kolkata', 'FMDD Mon') $$;

create function private.fy(ts timestamptz) returns text
language sql stable set search_path = '' as $$
  select 'FY ' || y || '-' || lpad(((y + 1) % 100)::text, 2, '0')
  from (select (extract(year from (ts at time zone 'Asia/Kolkata') - interval '3 months'))::int as y) x
$$;

create function private.add_working_days(ts timestamptz, n integer) returns timestamptz
language plpgsql stable set search_path = '' as $$
declare d timestamptz := ts; left_ integer := n;
begin
  while left_ > 0 loop
    d := d + interval '1 day';
    if extract(isodow from d at time zone 'Asia/Kolkata') < 6 then left_ := left_ - 1; end if;
  end loop;
  return d;
end $$;

create function private.next_number(p_name text) returns bigint
language sql security definer set search_path = '' as $$
  insert into private.counters as c (name, value) values (p_name, 1)
  on conflict (name) do update set value = c.value + 1
  returning value
$$;

create function private.take_json(p_pay bigint, p_rate integer, p_waived bigint, p_fee bigint, p_gst bigint, p_take bigint) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('payPaise', p_pay, 'feeRateBp', p_rate, 'waivedPaise', p_waived, 'feePaise', p_fee, 'gstPaise', p_gst, 'takeHomePaise', p_take)
$$;

create function private.app_take(a public.applications) returns jsonb
language sql immutable set search_path = '' as $$
  select private.take_json(a.pay_paise, a.fee_rate_bp, a.waived_paise, a.fee_paise, a.gst_paise, a.take_home_paise)
$$;

-- ---------------------------------------------------------------------------
-- Ledger posting and invoices
-- ---------------------------------------------------------------------------
-- p_lines: [{"a": account, "o": owner, "d": debit, "c": credit}]. Zero lines are dropped; the trigger checks the balance.
create function private.post_txn(p_memo text, p_lines jsonb, p_reverses uuid default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare t uuid := gen_random_uuid();
begin
  insert into public.ledger_entries (txn_id, memo, account, owner_id, debit_paise, credit_paise, reverses)
  select t, p_memo, l ->> 'a', l ->> 'o', coalesce((l ->> 'd')::bigint, 0), coalesce((l ->> 'c')::bigint, 0), p_reverses
  from jsonb_array_elements(p_lines) l
  where coalesce((l ->> 'd')::bigint, 0) <> 0 or coalesce((l ->> 'c')::bigint, 0) <> 0;
  return t;
end $$;

create function private.reverse_txn(p_txn uuid, p_memo text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare lines jsonb;
begin
  if exists (select 1 from public.ledger_entries where reverses = p_txn) then raise exception 'already_reversed' using errcode = 'P0001'; end if;
  select jsonb_agg(jsonb_build_object('a', account, 'o', owner_id, 'd', credit_paise, 'c', debit_paise) order by id) into lines
  from public.ledger_entries where txn_id = p_txn;
  if lines is null then raise exception 'not_found' using errcode = 'P0001'; end if;
  return private.post_txn(p_memo, lines, p_txn);
end $$;

create function private.issue_invoice(p_kind text, p_taxable bigint, p_gst bigint, p_student uuid, p_earning uuid, p_withdrawal uuid, p_credit_for uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
declare y text := substr(private.fy(now()), 4);
begin
  insert into public.gst_invoices (number, kind, student_id, earning_id, withdrawal_id, taxable_paise, gst_paise, total_paise, credit_note_for)
  values ('B3D/' || y || '/' || lpad(private.next_number('invoice ' || y)::text, 6, '0'), p_kind, p_student, p_earning, p_withdrawal, p_taxable, p_gst, p_taxable + p_gst, p_credit_for);
end $$;

create function private.escrow_balance(p_gig uuid) returns bigint
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(credit_paise - debit_paise), 0)::bigint from public.ledger_entries where account = 'escrow' and owner_id = p_gig::text
$$;

-- ---------------------------------------------------------------------------
-- State machine
-- ---------------------------------------------------------------------------
-- Creates the Pending earning when a payer (or the 3-day clock, or Ops) approves.
create function private.approve_work(p_app uuid, p_at timestamptz, p_gross bigint, p_fee bigint, p_gst bigint, p_rate integer) returns uuid
language plpgsql security definer set search_path = '' as $$
declare a public.applications; g public.gigs; before_ bigint; tds bigint; eid uuid;
begin
  select * into a from public.applications where id = p_app;
  update public.applications set status = 'approved', change_request = null where id = p_app;
  if p_gross <= 0 then return null; end if; -- unpaid tasks create no earning
  select * into g from public.gigs where id = a.gig_id;
  select coalesce(sum(gross_paise), 0) into before_ from public.earnings where student_id = a.student_id and private.fy(pending_at) = private.fy(p_at);
  tds := round(greatest(0, before_ + p_gross - greatest(before_, 50000000)) * 10 / 10000.0)::bigint;
  insert into public.earnings (ref, student_id, application_id, gig_id, title, payer_name, kind, stage, gross_paise, fee_rate_bp, fee_paise, gst_paise, tds_paise, net_paise,
                               fee_locked_at, estimated_at, pending_at, hold_ends_at, seed)
  values ('ERN-' || (88000 + private.next_number('earning')), a.student_id, a.id, a.gig_id, g.title, g.payer_name, a.kind, 'pending', p_gross, p_rate, p_fee, p_gst, tds,
          p_gross - p_fee - p_gst - tds, a.applied_at, a.scope_accepted_at, p_at, p_at + interval '7 days', g.seed)
  returning id into eid;
  return eid;
end $$;

-- Applies the time rules for one student: auto-approve, end of hold, release from escrow.
create function private.settle(p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.applications; e public.earnings; held bigint; lines_txn uuid; funded timestamptz;
begin
  perform pg_advisory_xact_lock(hashtextextended('hustle:' || p_user::text, 0));
  -- 1. No reply within 3 days means approved.
  for a in select * from public.applications where student_id = p_user and status = 'in_review' and submitted_at <= now() - interval '3 days' for update loop
    insert into public.reviews (application_id, action, created_at) values (a.id, 'auto_approve', a.submitted_at + interval '3 days');
    perform private.approve_work(a.id, a.submitted_at + interval '3 days', a.pay_paise, a.fee_paise, a.gst_paise, a.fee_rate_bp);
  end loop;
  -- 2. Pending -> Approved once the 7-day hold has passed.
  update public.earnings set stage = 'approved', approved_at = hold_ends_at where student_id = p_user and stage = 'pending' and hold_ends_at <= now();
  -- 3. Approved -> Payable once the payer's escrow covers it. The fee is taken only now, from money actually paid.
  for e in select * from public.earnings where student_id = p_user and stage = 'approved' order by gig_id, pending_at loop
    perform pg_advisory_xact_lock(hashtextextended('escrow:' || e.gig_id::text, 0));
    select coalesce(sum(d.amount_paise), 0) into held from public.disputes d join public.applications x on x.id = d.application_id
      where x.gig_id = e.gig_id and d.decided_at is null;
    continue when private.escrow_balance(e.gig_id) - held < e.gross_paise;
    lines_txn := private.post_txn('Release ' || e.ref, jsonb_build_array(
      jsonb_build_object('a', 'escrow', 'o', e.gig_id, 'd', e.gross_paise),
      jsonb_build_object('a', 'student_payable', 'o', e.student_id, 'c', e.net_paise),
      jsonb_build_object('a', 'fee_revenue', 'o', e.student_id, 'c', e.fee_paise),
      jsonb_build_object('a', 'gst_payable', 'o', e.student_id, 'c', e.gst_paise),
      jsonb_build_object('a', 'tds_payable', 'o', e.student_id, 'c', e.tds_paise)));
    select max(at) into funded from public.ledger_entries where account = 'escrow' and owner_id = e.gig_id::text and credit_paise > 0;
    update public.earnings set stage = 'payable', payable_at = greatest(hold_ends_at, funded), release_txn = lines_txn where id = e.id;
    if e.fee_paise > 0 then perform private.issue_invoice('student_fee', e.fee_paise, e.gst_paise, e.student_id, e.id, null); end if;
    insert into public.tds_entries (student_id, earning_id, fy, gross_paise, tds_paise) values (e.student_id, e.id, private.fy(now()), e.gross_paise, e.tds_paise);
  end loop;
end $$;

create function private.payable_total(p_user uuid) returns bigint
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(net_paise - withdrawn_paise), 0)::bigint from public.earnings where student_id = p_user and stage = 'payable'
$$;

-- ---------------------------------------------------------------------------
-- Row Level Security. Students see their own rows only while their campus is at wave 3.
-- ---------------------------------------------------------------------------
create policy brands_read on public.brands for select to authenticated
  using (private.hustle_open() or private.is_ops() or exists (select 1 from public.staff_members s where s.user_id = (select auth.uid()) and s.active and s.brand_id = brands.id));
create policy gigs_read on public.gigs for select to authenticated using (private.can_see_gig(id));
create policy gig_campuses_read on public.gig_campuses for select to authenticated using (private.can_see_gig(gig_id));
create policy saved_gigs_read_own on public.saved_gigs for select to authenticated using (user_id = (select auth.uid()) and private.hustle_open());
create policy applications_read on public.applications for select to authenticated
  using ((student_id = (select auth.uid()) and private.hustle_open()) or private.is_gig_publisher(gig_id) or private.is_ops());
create policy work_milestones_read on public.work_milestones for select to authenticated using (private.can_see_application(application_id));
create policy proofs_read on public.proofs for select to authenticated using (private.can_see_application(application_id));
create policy reviews_read on public.reviews for select to authenticated using (private.can_see_application(application_id));
create policy disputes_read on public.disputes for select to authenticated using (private.can_see_application(application_id));
create policy earnings_read on public.earnings for select to authenticated using ((student_id = (select auth.uid()) and private.hustle_open()) or private.is_finance());
create policy payout_methods_read_own on public.payout_methods for select to authenticated using (user_id = (select auth.uid()) and private.hustle_open());
create policy withdrawals_read on public.withdrawals for select to authenticated using ((student_id = (select auth.uid()) and private.hustle_open()) or private.is_finance());
create policy withdrawal_alloc_read on public.withdrawal_allocations for select to authenticated
  using (exists (select 1 from public.withdrawals w where w.id = withdrawal_id and ((w.student_id = (select auth.uid()) and private.hustle_open()) or private.is_finance())));
create policy tds_read on public.tds_entries for select to authenticated using ((student_id = (select auth.uid()) and private.hustle_open()) or private.is_finance());
create policy ledger_read_finance on public.ledger_entries for select to authenticated using (private.is_finance());
create policy gst_invoices_read on public.gst_invoices for select to authenticated using ((student_id = (select auth.uid()) and private.hustle_open()) or private.is_finance());
create policy listings_read_campus on public.listings for select to authenticated
  using (private.is_ops() or (private.hustle_open() and campus_id = private.my_campus()
    and (seller_id = (select auth.uid()) or (removed_at is null and not private.blocked_between((select auth.uid()), seller_id)))));
create policy portfolio_settings_read_own on public.portfolio_settings for select to authenticated using (user_id = (select auth.uid()) and private.hustle_open());

grant select on public.brands, public.gigs, public.gig_campuses, public.saved_gigs, public.applications, public.work_milestones, public.proofs, public.reviews,
  public.disputes, public.earnings, public.payout_methods, public.withdrawals, public.withdrawal_allocations, public.tds_entries, public.ledger_entries,
  public.gst_invoices, public.listings, public.portfolio_settings to authenticated;
grant execute on function private.hustle_open(), private.is_finance(), private.is_gig_publisher(uuid), private.can_see_gig(uuid), private.can_see_application(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Gigs (H1-H3)
-- ---------------------------------------------------------------------------
create function private.gig_slots_left(g public.gigs) returns integer
language sql stable security definer set search_path = '' as $$
  select case when g.slots_total is null then null else greatest(0, g.slots_total -
    (select count(*)::integer from public.applications a where a.gig_id = g.id and a.status not in ('applied', 'shortlisted', 'declined'))) end
$$;

-- Typical days a publisher takes to pick someone. Null when there is no history: never invented.
create function private.reply_days(g public.gigs) returns integer
language sql stable security definer set search_path = '' as $$
  select case when count(*) > 0 then greatest(1, ceil(avg(extract(epoch from a.selected_at - a.applied_at)) / 86400.0))::integer end
  from public.applications a join public.gigs x on x.id = a.gig_id
  where a.selected_at is not null and (x.brand_id = g.brand_id or x.club_id = g.club_id)
$$;

create function private.gig_card(g public.gigs, uid uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare a public.applications; th record; take jsonb;
begin
  select * into a from public.applications where gig_id = g.id and student_id = uid;
  if a.id is not null then
    take := private.app_take(a);
  else
    select * into th from private.take_home(g.pay_paise, g.kind, private.lifetime_earned(uid));
    take := private.take_json(g.pay_paise, th.fee_rate_bp, th.waived_paise, th.fee_paise, th.gst_paise, th.take_home_paise);
  end if;
  return jsonb_build_object(
    'id', g.id, 'seed', g.seed, 'payerName', g.payer_name, 'payerShort', g.payer_short, 'payerLabel', g.payer_label, 'payerVerified', g.payer_verified,
    'tag', g.tag, 'title', g.title, 'chips', to_jsonb(g.chips), 'dueAtMs', private.hustle_ms(g.due_at), 'payPaise', g.pay_paise, 'payUnit', g.pay_unit, 'kind', g.kind,
    'takeHome', take, 'slotsLeft', private.gig_slots_left(g), 'slotsTotal', g.slots_total,
    'saved', exists (select 1 from public.saved_gigs s where s.user_id = uid and s.gig_id = g.id), 'applied', a.id is not null);
end $$;

create function public.hustle_list_gigs(p_filter text default 'for-you') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle();
begin
  perform private.settle(uid);
  return coalesce((
    select jsonb_agg(private.gig_card(g, uid) order by (g.tag = 'featured') desc nulls last, g.created_at desc, g.title)
    from public.gigs g join public.gig_campuses c on c.gig_id = g.id and c.campus_id = private.my_campus()
    where g.status = 'open' and (p_filter = 'for-you' or g.cat = p_filter)), '[]'::jsonb);
end $$;

create function private.visible_gig(p_gig uuid) returns public.gigs
language plpgsql stable security definer set search_path = '' as $$
declare g public.gigs;
begin
  select * into g from public.gigs where id = p_gig;
  if g.id is null or not private.can_see_gig(p_gig) then raise exception 'not_found' using errcode = 'P0001'; end if;
  return g;
end $$;

create function public.hustle_get_gig(p_gig uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle(); g public.gigs; paid integer; lost integer; trust jsonb;
begin
  perform private.settle(uid);
  g := private.visible_gig(p_gig);
  select count(distinct e.student_id) into paid from public.earnings e join public.gigs x on x.id = e.gig_id
    where e.stage in ('payable', 'processing', 'paid') and (x.brand_id = g.brand_id or x.club_id = g.club_id);
  select count(*) into lost from public.disputes d join public.applications a on a.id = d.application_id join public.gigs x on x.id = a.gig_id
    where d.awarded_paise > 0 and (x.brand_id = g.brand_id or x.club_id = g.club_id);
  trust := case when paid > 0 then jsonb_build_array(jsonb_build_object('label', 'paid students on Bunk3d', 'value', paid::text, 'basis', 'verified')) else '[]'::jsonb end;
  trust := trust
    || coalesce((select jsonb_agg(jsonb_build_object('label', f ->> 'label', 'value', f ->> 'value', 'basis', 'claimed')) from jsonb_array_elements(g.claimed_facts) f), '[]'::jsonb)
    || jsonb_build_array(jsonb_build_object('label', 'lost disputes', 'value', lost::text, 'basis', 'verified'));
  return private.gig_card(g, uid) || jsonb_build_object(
    'sponsored', g.sponsored, 'deliverables', to_jsonb(g.deliverables), 'deadlineAtMs', private.hustle_ms(g.due_at), 'paidWhen', g.paid_when, 'trust', trust,
    'scopeNote', g.scope_note, 'applicationId', (select a.id from public.applications a where a.gig_id = g.id and a.student_id = uid));
end $$;

create function public.hustle_toggle_save_gig(p_gig uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle(); g public.gigs;
begin
  g := private.visible_gig(p_gig);
  delete from public.saved_gigs where user_id = uid and gig_id = g.id;
  if found then return false; end if;
  insert into public.saved_gigs (user_id, gig_id) values (uid, g.id);
  return true;
end $$;

create function private.attachable(uid uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'tag', 'PAID GIG', 'label', g.title, 'verified', true) order by a.applied_at desc), '[]'::jsonb)
  from public.applications a join public.gigs g on g.id = a.gig_id
  where a.student_id = uid and a.status in ('approved', 'paid') and a.pay_paise > 0
$$;

create function private.scope_of(g public.gigs) returns text
language sql immutable set search_path = '' as $$
  select array_to_string(g.deliverables || case when g.scope_note is null then '{}'::text[] else array[g.scope_note] end, '. ')
$$;

create function public.hustle_preview_application(p_gig uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle(); g public.gigs; c jsonb;
begin
  perform private.settle(uid);
  g := private.visible_gig(p_gig);
  c := private.gig_card(g, uid);
  return jsonb_build_object('gigId', g.id, 'gigTitle', g.title, 'payerName', g.payer_name, 'payPaise', g.pay_paise, 'payUnit', g.pay_unit, 'scopeText', private.scope_of(g),
    'takeHome', c -> 'takeHome', 'availabilityQuestion', g.availability_question, 'attachable', private.attachable(uid), 'replyDays', private.reply_days(g));
end $$;

-- Applying is free and locks the fee. Nothing here ever charges the student.
create function public.hustle_apply(p_gig uuid, p_pitch text, p_portfolio text[], p_availability text, p_scope_accepted boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle(); g public.gigs; th record; a public.applications; ids text[] := coalesce(p_portfolio, '{}');
begin
  perform private.require_poster();
  perform private.settle(uid);
  g := private.visible_gig(p_gig);
  if p_scope_accepted is not true then raise exception 'scope_not_accepted' using errcode = 'P0001'; end if;
  if exists (select 1 from public.applications where gig_id = g.id and student_id = uid) then raise exception 'already_applied' using errcode = 'P0001'; end if;
  perform 1 from public.gigs where id = g.id for update;
  if g.status <> 'open' or not exists (select 1 from public.gig_campuses where gig_id = g.id and campus_id = private.my_campus())
     or private.is_gig_publisher(g.id) then raise exception 'not_found' using errcode = 'P0001'; end if;
  if private.gig_slots_left(g) = 0 then raise exception 'gig_full' using errcode = 'P0001'; end if;
  if not (ids <@ array(select x ->> 'id' from jsonb_array_elements(private.attachable(uid)) x)) then raise exception 'not_found' using errcode = 'P0001'; end if;
  select * into th from private.take_home(g.pay_paise, g.kind, private.lifetime_earned(uid));
  insert into public.applications (gig_id, student_id, pitch, portfolio_ids, availability, scope_text, scope_accepted_at, kind, pay_paise, fee_rate_bp, waived_paise, fee_paise, gst_paise, take_home_paise)
  values (g.id, uid, left(coalesce(p_pitch, ''), 1000), ids, case when p_availability = 'part' then 'part' else 'yes' end, private.scope_of(g), now(), g.kind, g.pay_paise,
          th.fee_rate_bp, th.waived_paise, th.fee_paise, th.gst_paise, th.take_home_paise)
  returning * into a;
  insert into public.work_milestones (application_id, idx, label) select a.id, (m.n - 1)::smallint, m.label from unnest(g.milestones) with ordinality m(label, n);
  return jsonb_build_object('id', a.id, 'gigId', g.id, 'status', 'applied', 'appliedAtMs', private.hustle_ms(a.applied_at), 'scopeAcceptedAtMs', private.hustle_ms(a.scope_accepted_at),
    'lockedTakeHome', private.app_take(a), 'costToApplyPaise', 0, 'replyDays', private.reply_days(g));
end $$;

-- ---------------------------------------------------------------------------
-- My Work (H4-H7)
-- ---------------------------------------------------------------------------
create function private.work_tab(a public.applications) returns text
language sql stable security definer set search_path = '' as $$
  select case
    when a.status = 'declined' then null
    when a.status in ('applied', 'shortlisted') then 'applied'
    when a.status in ('approved', 'paid') then 'done'
    when exists (select 1 from public.disputes d where d.application_id = a.id and d.decided_at is not null) then 'done'
    else 'active' end
$$;

create function public.hustle_list_work(p_tab text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle(); a public.applications; g public.gigs; d public.disputes; eid uuid; nx text; total integer; done_ integer; rd integer;
  target text; target_id uuid; pct integer; out_ jsonb := '[]'::jsonb;
begin
  perform private.settle(uid);
  for a in select * from public.applications x where x.student_id = uid and private.work_tab(x) = p_tab order by x.applied_at desc loop
    select * into g from public.gigs where id = a.gig_id;
    select * into d from public.disputes where application_id = a.id;
    select id into eid from public.earnings where application_id = a.id;
    select count(*), count(*) filter (where m.done) into total, done_ from public.work_milestones m where m.application_id = a.id;
    rd := case when a.status = 'applied' then private.reply_days(g) end;
    nx := case a.status
      when 'applied' then case when rd is null then 'Waiting for the payer to reply' else 'Reply expected by ' || to_char((a.applied_at + rd * interval '1 day') at time zone 'Asia/Kolkata', 'Dy') end
      when 'shortlisted' then 'Shortlisted. The payer will message you'
      when 'in_progress' then done_ || ' of ' || total || ' done' || coalesce(' · due ' || to_char(g.due_at at time zone 'Asia/Kolkata', 'Dy'), '')
      when 'in_review' then 'Reviewer replies by ' || to_char((a.submitted_at + interval '3 days') at time zone 'Asia/Kolkata', 'Dy') || ', or it auto-approves'
      when 'changes_asked' then 'Changes asked'
      when 'rejected' then case when d.decided_at is not null then 'Ops decided. Closed' else 'You can open a dispute' end
      when 'in_dispute' then case when d.evidence_sent_at is null and now() < d.opened_at + interval '48 hours' then 'Add your evidence within 48h' else 'Ops reviewing' end
      when 'approved' then case when eid is null then 'Approved' else 'Approved · ' || initcap((select stage from public.earnings where id = eid)) || ' in My Bag' end
      else 'Paid ' || private.day_month(coalesce(a.paid_at, now())) end;
    pct := case a.status when 'in_progress' then round(done_ * 100.0 / greatest(1, total))::integer when 'changes_asked' then 80
      when 'applied' then 0 when 'shortlisted' then 0 else 100 end;
    target := case when a.status in ('applied', 'shortlisted') then 'gig' when a.status = 'in_progress' then 'workspace'
      when a.status in ('in_review', 'changes_asked') then 'proof' when a.status = 'rejected' and d.id is null then 'proof'
      when a.status in ('rejected', 'in_dispute') then 'dispute' when eid is not null then 'earning' else 'proof' end;
    target_id := case target when 'gig' then g.id when 'earning' then eid else a.id end;
    out_ := out_ || jsonb_build_object('id', a.id, 'seed', g.seed, 'gigId', g.id, 'payerName', g.payer_name, 'payerKind', g.payer_label, 'title', g.title, 'status', a.status,
      'next', nx, 'payPaise', a.pay_paise, 'takeHomePaise', a.take_home_paise, 'progressPct', pct, 'target', target, 'targetId', target_id);
  end loop;
  return out_;
end $$;

create function public.hustle_work_counts() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle();
begin
  perform private.settle(uid);
  return (select jsonb_build_object('applied', count(*) filter (where private.work_tab(a) = 'applied'),
    'active', count(*) filter (where private.work_tab(a) = 'active'), 'done', count(*) filter (where private.work_tab(a) = 'done'))
    from public.applications a where a.student_id = uid);
end $$;

-- The caller's own application, settled and locked for this transaction.
create function private.my_work(p_work uuid) returns public.applications
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle(); a public.applications;
begin
  perform private.settle(uid);
  select * into a from public.applications where id = p_work and student_id = uid for update;
  if a.id is null then raise exception 'not_found' using errcode = 'P0001'; end if;
  return a;
end $$;

create function private.workspace_view(p_work uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('workId', a.id, 'seed', g.seed, 'gigId', g.id, 'title', g.title, 'payerName', g.payer_name, 'payPaise', a.pay_paise, 'takeHome', private.app_take(a),
    'dueAtMs', private.hustle_ms(g.due_at), 'status', a.status,
    'milestones', (select coalesce(jsonb_agg(jsonb_build_object('label', m.label, 'done', m.done) order by m.idx), '[]'::jsonb) from public.work_milestones m where m.application_id = a.id),
    'briefFrom', g.reviewer_name, 'briefFiles', g.brief_files, 'lastMessage', null, 'scopeAcceptedAtMs', private.hustle_ms(a.scope_accepted_at))
  from public.applications a join public.gigs g on g.id = a.gig_id where a.id = p_work
$$;

create function public.hustle_get_workspace(p_work uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare a public.applications := private.my_work(p_work);
begin
  if a.status in ('applied', 'shortlisted', 'declined') then raise exception 'not_in_state' using errcode = 'P0001'; end if;
  return private.workspace_view(a.id);
end $$;

create function public.hustle_toggle_milestone(p_work uuid, p_index integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare a public.applications := private.my_work(p_work);
begin
  if a.status not in ('in_progress', 'changes_asked') then raise exception 'not_in_state' using errcode = 'P0001'; end if;
  update public.work_milestones set done = not done where application_id = a.id and idx = p_index;
  if not found then raise exception 'not_found' using errcode = 'P0001'; end if;
  return private.workspace_view(a.id);
end $$;

create function private.proof_view(p_work uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('workId', a.id, 'title', g.title, 'payPaise', a.pay_paise, 'takeHome', private.app_take(a),
    'status', case when a.status = 'in_review' then 'in_review' when a.status = 'changes_asked' then 'changes_asked' when a.status in ('approved', 'paid') then 'approved'
                   when a.status in ('rejected', 'in_dispute') then 'rejected' else 'working' end,
    'files', coalesce(p.files, '[]'::jsonb), 'requiredFilesLabel', 'Files required by the brief', 'note', coalesce(p.note, ''),
    'reviewerName', g.reviewer_name, 'reviewerRole', g.reviewer_role || ', ' || g.payer_name, 'submittedAtMs', private.hustle_ms(a.submitted_at),
    'reviewDeadlineAtMs', case when a.status = 'in_review' then private.hustle_ms(a.submitted_at + interval '3 days') end,
    'autoApproved', exists (select 1 from public.reviews r where r.application_id = a.id and r.action = 'auto_approve'),
    'revisionsUsed', a.revisions_used, 'revisionsMax', 2, 'changeRequest', a.change_request,
    'earningId', (select e.id from public.earnings e where e.application_id = a.id), 'canDispute', a.status in ('approved', 'rejected', 'in_dispute'),
    'ready', coalesce((select bool_and(m.done) from public.work_milestones m where m.application_id = a.id), false))
  from public.applications a join public.gigs g on g.id = a.gig_id left join public.proofs p on p.application_id = a.id where a.id = p_work
$$;

create function public.hustle_get_proof(p_work uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare a public.applications := private.my_work(p_work);
begin
  return private.proof_view(a.id);
end $$;

-- Keeps only name and sizeLabel of at most 10 files.
create function private.clean_files(p_files jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare out_ jsonb;
begin
  if p_files is null or jsonb_typeof(p_files) <> 'array' or jsonb_array_length(p_files) > 10 then raise exception 'proof_files_required' using errcode = 'P0001'; end if;
  if exists (select 1 from jsonb_array_elements(p_files) f where coalesce(char_length(btrim(f ->> 'name')), 0) not between 1 and 200) then
    raise exception 'proof_files_required' using errcode = 'P0001';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('name', btrim(f ->> 'name'), 'sizeLabel', left(coalesce(f ->> 'sizeLabel', ''), 20))), '[]'::jsonb) into out_
  from jsonb_array_elements(p_files) f;
  return out_;
end $$;

create function private.write_proof(p_work uuid, p_note text, p_files jsonb) returns void
language sql security definer set search_path = '' as $$
  insert into public.proofs (application_id, note, files) values (p_work, left(coalesce(p_note, ''), 4000), p_files)
  on conflict (application_id) do update set note = excluded.note, files = excluded.files, updated_at = now()
$$;

create function public.hustle_save_proof_draft(p_work uuid, p_note text, p_files jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare a public.applications := private.my_work(p_work);
begin
  if a.status not in ('in_progress', 'changes_asked') then raise exception 'not_in_state' using errcode = 'P0001'; end if;
  perform private.write_proof(a.id, p_note, private.clean_files(p_files));
  return private.proof_view(a.id);
end $$;

create function public.hustle_submit_proof(p_work uuid, p_note text, p_files jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare a public.applications := private.my_work(p_work); f jsonb;
begin
  if a.status not in ('in_progress', 'changes_asked') then raise exception 'not_in_state' using errcode = 'P0001'; end if;
  if exists (select 1 from public.work_milestones where application_id = a.id and not done) then raise exception 'milestones_incomplete' using errcode = 'P0001'; end if;
  f := private.clean_files(p_files);
  if jsonb_array_length(f) = 0 then raise exception 'proof_files_required' using errcode = 'P0001'; end if;
  perform private.write_proof(a.id, p_note, f);
  update public.applications set status = 'in_review', submitted_at = now(), change_request = null where id = a.id;
  return private.proof_view(a.id);
end $$;

create function private.dispute_view(p_work uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', d.id, 'code', d.code, 'workId', a.id, 'title', g.title, 'payerName', g.payer_name, 'amountPaise', d.amount_paise,
    'rejectionReason', d.rejection_reason, 'openedAtMs', private.hustle_ms(d.opened_at), 'evidenceDeadlineAtMs', private.hustle_ms(d.opened_at + interval '48 hours'),
    'canAddEvidence', d.evidence_sent_at is null and d.decided_at is null and now() < d.opened_at + interval '48 hours',
    'statement', d.statement, 'attachments', to_jsonb(d.attachments), 'evidenceSentAtMs', private.hustle_ms(d.evidence_sent_at),
    'status', case when d.decided_at is not null then 'decided' when d.evidence_sent_at is not null then 'evidence_received' else 'open' end,
    'decisionByMs', private.hustle_ms(d.opened_at + interval '7 days'),
    'timeline', jsonb_build_array(
      jsonb_build_object('kind', 'submitted', 'atMs', private.hustle_ms(a.submitted_at), 'label', 'Proof submitted'),
      jsonb_build_object('kind', 'rejected', 'atMs', private.hustle_ms(d.rejected_at), 'label', 'Rejected by ' || g.payer_name),
      jsonb_build_object('kind', 'opened', 'atMs', private.hustle_ms(d.opened_at), 'label', 'You opened a dispute'),
      case when d.evidence_sent_at is not null then jsonb_build_object('kind', 'evidence', 'atMs', private.hustle_ms(d.evidence_sent_at), 'label', 'Evidence received · Ops reviewing')
           else jsonb_build_object('kind', 'evidence', 'atMs', private.hustle_ms(d.opened_at + interval '48 hours'), 'label', 'Add your evidence') end)
      || case when d.decided_at is null then '[]'::jsonb else jsonb_build_array(jsonb_build_object('kind', 'decision', 'atMs', private.hustle_ms(d.decided_at), 'label', 'Ops decided')) end,
    'inEscrow', true, 'feeChargedPaise', 0)
  from public.disputes d join public.applications a on a.id = d.application_id join public.gigs g on g.id = a.gig_id where a.id = p_work
$$;

create function public.hustle_get_dispute(p_work uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare a public.applications := private.my_work(p_work); d jsonb; can_ boolean;
begin
  d := private.dispute_view(a.id);
  can_ := d is null and a.status = 'rejected';
  return jsonb_build_object('dispute', d, 'canOpen', can_,
    'cannotOpenReason', case when d is null and not can_ then 'A dispute can be opened only after the payer rejects your work. Message them first if something looks off.' end,
    'workTitle', (select title from public.gigs where id = a.gig_id));
end $$;

create function public.hustle_open_dispute(p_work uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare a public.applications := private.my_work(p_work);
begin
  if a.status <> 'rejected' or exists (select 1 from public.disputes where application_id = a.id) then raise exception 'cannot_open_dispute' using errcode = 'P0001'; end if;
  insert into public.disputes (code, application_id, student_id, amount_paise, rejection_reason, rejected_at)
  values ('D-' || (2000 + private.next_number('dispute')), a.id, a.student_id, a.pay_paise, coalesce(a.rejection_reason, 'Rejected by the payer.'), coalesce(a.rejected_at, now()));
  update public.applications set status = 'in_dispute' where id = a.id;
  return private.dispute_view(a.id);
end $$;

create function public.hustle_add_dispute_evidence(p_work uuid, p_statement text, p_attachments text[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare a public.applications := private.my_work(p_work); d public.disputes;
begin
  select * into d from public.disputes where application_id = a.id for update;
  if d.id is null then raise exception 'not_in_state' using errcode = 'P0001'; end if;
  if d.evidence_sent_at is not null or d.decided_at is not null or now() >= d.opened_at + interval '48 hours' then
    raise exception 'evidence_window_closed' using errcode = 'P0001';
  end if;
  update public.disputes set statement = left(coalesce(p_statement, ''), 4000),
    attachments = array(select left(x, 200) from unnest(coalesce(p_attachments, '{}')) x limit 10), evidence_sent_at = now() where id = d.id;
  return private.dispute_view(a.id);
end $$;

-- ---------------------------------------------------------------------------
-- Publisher actions (Crew HQ / Collab HQ). Only the gig's publisher, never the student whose work it is.
-- ---------------------------------------------------------------------------
create function private.publisher_application(p_app uuid) returns public.applications
language plpgsql security definer set search_path = '' as $$
declare a public.applications;
begin
  select * into a from public.applications where id = p_app;
  if a.id is null or not private.is_gig_publisher(a.gig_id) or a.student_id = (select auth.uid()) then raise exception 'forbidden' using errcode = '42501'; end if;
  perform private.settle(a.student_id);
  select * into a from public.applications where id = p_app for update;
  return a;
end $$;

create function public.hustle_publisher_applications(p_gig uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  if not private.is_gig_publisher(p_gig) then raise exception 'forbidden' using errcode = '42501'; end if;
  for s in select student_id from public.applications where gig_id = p_gig order by student_id loop
    perform private.settle(s);
  end loop;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'status', a.status, 'name', p.name, 'year', p.year, 'dept', p.dept, 'pitch', a.pitch,
      'availability', a.availability, 'appliedAtMs', private.hustle_ms(a.applied_at), 'submittedAtMs', private.hustle_ms(a.submitted_at),
      'reviewDeadlineAtMs', case when a.status = 'in_review' then private.hustle_ms(a.submitted_at + interval '3 days') end,
      'revisionsUsed', a.revisions_used, 'note', coalesce(pr.note, ''), 'files', coalesce(pr.files, '[]'::jsonb)) order by a.applied_at)
    from public.applications a left join public.profiles p on p.user_id = a.student_id left join public.proofs pr on pr.application_id = a.id
    where a.gig_id = p_gig), '[]'::jsonb);
end $$;

create function public.hustle_publisher_set_application(p_app uuid, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.applications := private.publisher_application(p_app); g public.gigs;
begin
  if a.status not in ('applied', 'shortlisted') or p_status not in ('shortlisted', 'selected', 'declined') then raise exception 'not_in_state' using errcode = 'P0001'; end if;
  if p_status = 'selected' then
    select * into g from public.gigs where id = a.gig_id for update;
    if private.gig_slots_left(g) = 0 then raise exception 'gig_full' using errcode = 'P0001'; end if;
    update public.applications set status = 'in_progress', selected_at = now() where id = a.id;
  else
    update public.applications set status = p_status where id = a.id;
  end if;
  perform private.audit('gig.application.' || p_status, 'application', a.id::text);
end $$;

-- p_action: 'approve' | 'changes' | 'reject'. The amount is the one locked at apply: a reviewer cannot change it.
create function public.hustle_publisher_review(p_app uuid, p_action text, p_note text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.applications := private.publisher_application(p_app); n text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if a.status <> 'in_review' or p_action not in ('approve', 'changes', 'reject') then raise exception 'not_in_state' using errcode = 'P0001'; end if;
  if p_action <> 'approve' and n is null then raise exception 'reason_required' using errcode = 'P0001'; end if;
  if p_action = 'changes' and a.revisions_used >= 2 then raise exception 'no_revisions_left' using errcode = 'P0001'; end if;
  insert into public.reviews (application_id, reviewer_id, action, note) values (a.id, (select auth.uid()), p_action, left(n, 2000));
  if p_action = 'approve' then
    perform private.approve_work(a.id, now(), a.pay_paise, a.fee_paise, a.gst_paise, a.fee_rate_bp);
  elsif p_action = 'changes' then
    update public.applications set status = 'changes_asked', change_request = left(n, 2000), revisions_used = revisions_used + 1 where id = a.id;
  else
    update public.applications set status = 'rejected', rejection_reason = left(n, 2000), rejected_at = now(), change_request = null where id = a.id;
  end if;
  perform private.audit('gig.review.' || p_action, 'application', a.id::text);
end $$;

-- Ops decides a dispute. Whatever is awarded is released with no Bunk3d fee.
create function public.hustle_ops_decide_dispute(p_dispute uuid, p_award_paise bigint, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare d public.disputes; a public.applications;
begin
  if not private.is_ops() then raise exception 'forbidden' using errcode = '42501'; end if;
  select * into d from public.disputes where id = p_dispute for update;
  if d.id is null or d.decided_at is not null then raise exception 'not_in_state' using errcode = 'P0001'; end if;
  if d.evidence_sent_at is null and now() < d.opened_at + interval '48 hours' then raise exception 'evidence_window_open' using errcode = 'P0001'; end if;
  if p_award_paise is null or p_award_paise < 0 or p_award_paise > d.amount_paise then raise exception 'invalid_amount' using errcode = 'P0001'; end if;
  if coalesce(btrim(p_note), '') = '' then raise exception 'reason_required' using errcode = 'P0001'; end if;
  update public.disputes set decided_at = now(), decided_by = (select auth.uid()), awarded_paise = p_award_paise, decision_note = btrim(p_note) where id = d.id;
  select * into a from public.applications where id = d.application_id for update;
  if p_award_paise > 0 then
    perform private.approve_work(a.id, now(), p_award_paise, 0, 0, 0);
  else
    update public.applications set status = 'rejected' where id = a.id;
  end if;
  perform private.audit('gig.dispute.decide', 'dispute', d.id::text, jsonb_build_object('awarded_paise', p_award_paise));
end $$;

-- ---------------------------------------------------------------------------
-- My Bag (B1-B5)
-- ---------------------------------------------------------------------------
create function private.setup_view(uid uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m public.payout_methods; pan_ boolean; upi_ boolean; con boolean; nx text;
begin
  select * into m from public.payout_methods where user_id = uid;
  pan_ := m.pan_masked is not null; upi_ := m.upi_verified_at is not null; con := m.consent_at is not null;
  nx := case when not pan_ then 'pan' when not upi_ then 'upi' when not con then 'consent' end;
  return jsonb_build_object('steps', jsonb_build_array(
      jsonb_build_object('key', 'pan', 'done', pan_, 'summary', case when pan_ then m.pan_masked || case when m.pan_name_verified_at is null then ' · name check pending' else ' · name matches' end end),
      jsonb_build_object('key', 'upi', 'done', upi_, 'summary', case when upi_ then m.upi_id || ' · ₹1 test credit received' end),
      jsonb_build_object('key', 'consent', 'done', con, 'summary', case when con then 'Agreed' end)),
    'doneCount', pan_::int + upi_::int + con::int, 'complete', nx is null, 'upiId', case when upi_ then m.upi_id end, 'next', nx);
end $$;

create function private.payout_ready(uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.payout_methods where user_id = uid and pan_masked is not null and upi_verified_at is not null and consent_at is not null)
$$;

create function public.hustle_get_bag() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle(); states jsonb; paid bigint;
begin
  perform private.settle(uid);
  select coalesce(sum(amount_paise), 0) into paid from public.withdrawals where student_id = uid and status = 'paid' and private.fy(settled_at) = private.fy(now());
  states := jsonb_build_array(
    (select jsonb_build_object('stage', 'estimated', 'paise', coalesce(sum(take_home_paise), 0), 'count', count(*))
       from public.applications where student_id = uid and status in ('in_progress', 'changes_asked', 'in_review') and pay_paise > 0),
    (select jsonb_build_object('stage', 'pending', 'paise', coalesce(sum(net_paise), 0), 'count', count(*)) from public.earnings where student_id = uid and stage = 'pending'),
    (select jsonb_build_object('stage', 'approved', 'paise', coalesce(sum(net_paise), 0), 'count', count(*)) from public.earnings where student_id = uid and stage = 'approved'),
    (select jsonb_build_object('stage', 'processing', 'paise', coalesce(sum(amount_paise), 0), 'count', count(*)) from public.withdrawals where student_id = uid and status = 'processing'),
    jsonb_build_object('stage', 'paid', 'paise', paid, 'count', (select count(*) from public.earnings where student_id = uid and stage = 'paid')));
  return jsonb_build_object(
    'payablePaise', private.payable_total(uid),
    'payableCount', (select count(*) from public.earnings where student_id = uid and stage = 'payable' and net_paise > withdrawn_paise),
    'states', states,
    'disputedPaise', (select coalesce(sum(amount_paise), 0) from public.disputes where student_id = uid and decided_at is null),
    'nextPayableAtMs', (select private.hustle_ms(min(hold_ends_at)) from public.earnings where student_id = uid and stage = 'pending'),
    'paidThisFyPaise', paid, 'fy', private.fy(now()), 'payoutReady', private.payout_ready(uid));
end $$;

create function public.hustle_get_earning(p_earning uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle(); e public.earnings; reached integer; steps jsonb;
begin
  perform private.settle(uid);
  select * into e from public.earnings where id = p_earning and student_id = uid;
  if e.id is null then raise exception 'not_found' using errcode = 'P0001'; end if;
  reached := array_position(array['estimated', 'pending', 'approved', 'payable', 'processing', 'paid'], e.stage);
  select jsonb_agg(jsonb_build_object('stage', s.stage, 'label', initcap(s.stage), 'atMs', case when s.n <= reached then private.hustle_ms(s.at) end, 'note', s.note) order by s.n) into steps
  from (values (1, 'estimated', e.estimated_at, 'Accepted'), (2, 'pending', e.pending_at, 'Approved · 7-day hold'), (3, 'approved', e.approved_at, 'Escrow confirmed'),
               (4, 'payable', e.payable_at, 'Withdraw from ₹100'), (5, 'processing', e.processing_at, 'Sent to UPI'), (6, 'paid', e.paid_at, 'Landed in bank')) s(n, stage, at, note);
  return jsonb_build_object('id', e.id, 'seed', e.seed, 'ref', e.ref, 'title', e.title, 'payerName', e.payer_name, 'workId', e.application_id, 'gigId', e.gig_id, 'stage', e.stage,
    'grossPaise', e.gross_paise, 'kind', e.kind, 'feeRateBp', e.fee_rate_bp, 'feePaise', e.fee_paise, 'gstPaise', e.gst_paise, 'tdsPaise', e.tds_paise, 'netPaise', e.net_paise,
    'feeLockedAtMs', private.hustle_ms(e.fee_locked_at), 'steps', steps, 'payableFromAtMs', private.hustle_ms(e.hold_ends_at), 'canDispute', e.stage in ('pending', 'approved'));
end $$;

create function public.hustle_get_payout_setup() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle();
begin
  return private.setup_view(uid);
end $$;

create function private.require_payout_student() returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := private.require_hustle();
begin
  if not private.is_verified() then raise exception 'verify_required' using errcode = 'P0001'; end if;
  return uid;
end $$;

-- Step 1. The full PAN is stored encrypted and is never returned to any client.
create function public.hustle_verify_pan(p_pan text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_payout_student(); pan text := upper(btrim(coalesce(p_pan, ''))); k text;
begin
  if pan !~ '^[A-Z]{5}[0-9]{4}[A-Z]$' then raise exception 'invalid_pan' using errcode = 'P0001'; end if;
  select decrypted_secret into k from vault.decrypted_secrets where name = 'hustle_pan_key';
  if k is null then raise exception 'pan_key_missing' using errcode = 'P0001'; end if;
  insert into private.pan_vault (user_id, pan_enc) values (uid, extensions.pgp_sym_encrypt(pan, k))
  on conflict (user_id) do update set pan_enc = excluded.pan_enc, updated_at = now();
  insert into public.payout_methods (user_id, pan_masked) values (uid, left(pan, 5) || '••••' || right(pan, 1))
  on conflict (user_id) do update set pan_masked = excluded.pan_masked, pan_name_verified_at = null, updated_at = now();
  return private.setup_view(uid);
end $$;

-- Step 2 (needs step 1). Records the UPI id; the Rs 1 penny drop is sent and confirmed by the server only.
create function public.hustle_start_upi(p_upi text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_payout_student(); upi text := btrim(coalesce(p_upi, '')); m public.payout_methods; fresh boolean;
begin
  select * into m from public.payout_methods where user_id = uid for update;
  if m.pan_masked is null then raise exception 'payout_setup_required' using errcode = 'P0001'; end if;
  if char_length(upi) > 320 or upi !~ '^[a-zA-Z0-9._-]{2,}@[a-zA-Z][a-zA-Z0-9]{1,63}$' then raise exception 'invalid_upi' using errcode = 'P0001'; end if;
  if m.upi_verified_at is not null and m.upi_id = upi then return private.setup_view(uid); end if;
  fresh := m.penny_window_started is null or m.penny_window_started <= now() - interval '1 day';
  if not fresh and m.penny_sends >= 5 then raise exception 'rate_limited' using errcode = 'P0001'; end if;
  update public.payout_methods set upi_id = upi, upi_verified_at = null, penny_ref = null, updated_at = now(),
    penny_sends = case when fresh then 1 else penny_sends + 1 end, penny_window_started = case when fresh then now() else penny_window_started end
  where user_id = uid;
  return private.setup_view(uid);
end $$;

create function public.hustle_agree_payout_consent() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_payout_student();
begin
  update public.payout_methods set consent_at = coalesce(consent_at, now()), updated_at = now() where user_id = uid and pan_masked is not null and upi_verified_at is not null;
  if not found then raise exception 'payout_setup_required' using errcode = 'P0001'; end if;
  return private.setup_view(uid);
end $$;

create function public.hustle_get_withdraw_options() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle();
begin
  perform private.settle(uid);
  return jsonb_build_object('payablePaise', private.payable_total(uid), 'minPaise', 10000,
    'upiId', (select upi_id from public.payout_methods where user_id = uid and upi_verified_at is not null), 'payoutReady', private.payout_ready(uid),
    'speeds', jsonb_build_array(
      jsonb_build_object('key', 'standard', 'label', 'Standard · free', 'feePaise', 0, 'etaLabel', '2–3 working days'),
      jsonb_build_object('key', 'instant', 'label', 'Instant · ₹15', 'feePaise', 1500, 'etaLabel', 'usually under 1 hour')));
end $$;

create function private.withdraw_quote(p_amount bigint, p_payable bigint, p_speed text) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('amountPaise', p_amount, 'feePaise', f, 'receivePaise', greatest(0, p_amount - f),
    'ok', p_amount >= 10000 and p_amount <= p_payable,
    'error', case when p_amount < 10000 then 'below_minimum' when p_amount > p_payable then 'above_payable' end)
  from (select case when p_speed = 'instant' then 1500 else 0 end as f) x
$$;

create function public.hustle_quote_withdrawal(p_amount_paise bigint, p_speed text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle();
begin
  perform private.settle(uid);
  return private.withdraw_quote(coalesce(p_amount_paise, 0), private.payable_total(uid), p_speed);
end $$;

create function private.withdrawal_view(w public.withdrawals) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('id', w.id, 'ref', w.ref, 'amountPaise', w.amount_paise, 'feePaise', w.fee_paise, 'receivePaise', w.receive_paise, 'speed', w.speed,
    'upiId', w.upi_id, 'status', w.status, 'createdAtMs', private.hustle_ms(w.created_at), 'expectedAtMs', private.hustle_ms(w.expected_at), 'note', w.note)
$$;

-- Idempotent: repeating a request with the same key returns the first withdrawal and moves no more money.
create function public.hustle_withdraw(p_amount_paise bigint, p_speed text, p_key text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle(); w public.withdrawals; q jsonb; e public.earnings; need bigint; take bigint; fee bigint;
begin
  if p_speed is null or p_speed not in ('standard', 'instant') or p_key is null or char_length(p_key) not between 8 and 100 then
    raise exception 'not_in_state' using errcode = 'P0001';
  end if;
  perform private.settle(uid); -- also takes the per-student lock, so two requests cannot spend the same money
  select * into w from public.withdrawals where student_id = uid and idempotency_key = p_key;
  if w.id is not null then
    if w.amount_paise <> p_amount_paise or w.speed <> p_speed then raise exception 'not_in_state' using errcode = 'P0001'; end if;
    return private.withdrawal_view(w);
  end if;
  if not private.payout_ready(uid) then raise exception 'payout_setup_required' using errcode = 'P0001'; end if;
  q := private.withdraw_quote(coalesce(p_amount_paise, 0), private.payable_total(uid), p_speed);
  if not (q ->> 'ok')::boolean then raise exception '%', q ->> 'error' using errcode = 'P0001'; end if;
  fee := (q ->> 'feePaise')::bigint;
  insert into public.withdrawals (ref, student_id, idempotency_key, amount_paise, fee_paise, receive_paise, speed, upi_id, expected_at)
  values ('WD-' || (55000 + private.next_number('withdrawal')), uid, p_key, p_amount_paise, fee, p_amount_paise - fee, p_speed,
          (select upi_id from public.payout_methods where user_id = uid),
          case when p_speed = 'instant' then now() + interval '1 hour' else private.add_working_days(now(), 3) end)
  returning * into w;
  need := p_amount_paise;
  for e in select * from public.earnings where student_id = uid and stage = 'payable' and net_paise > withdrawn_paise order by pending_at, id for update loop
    exit when need <= 0;
    take := least(e.net_paise - e.withdrawn_paise, need);
    need := need - take;
    insert into public.withdrawal_allocations (withdrawal_id, earning_id, paise) values (w.id, e.id, take);
    update public.earnings set withdrawn_paise = withdrawn_paise + take,
      stage = case when withdrawn_paise + take >= net_paise then 'processing' else stage end,
      processing_at = case when withdrawn_paise + take >= net_paise then now() else processing_at end
    where id = e.id;
  end loop;
  return private.withdrawal_view(w);
end $$;

create function public.hustle_get_withdrawal(p_withdrawal uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle(); w public.withdrawals;
begin
  select * into w from public.withdrawals where id = p_withdrawal and student_id = uid;
  if w.id is null then raise exception 'not_found' using errcode = 'P0001'; end if;
  return private.withdrawal_view(w);
end $$;

create function public.hustle_list_history(p_filter text default 'all') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle();
begin
  perform private.settle(uid);
  return coalesce((select jsonb_agg(r.row_ order by r.at desc) from (
    select e.pending_at as at, jsonb_build_object('id', e.id, 'kind', 'earning', 'title', e.title, 'meta', e.payer_name || ' · ' || private.day_month(e.pending_at) || ' · ' || e.ref,
      'atMs', private.hustle_ms(e.pending_at), 'amountPaise', e.net_paise, 'status', e.stage, 'earningId', e.id) as row_
    from public.earnings e where e.student_id = uid and e.stage <> 'estimated' and p_filter in ('all', 'earnings')
    union all
    select w.created_at, jsonb_build_object('id', w.id, 'kind', 'withdrawal', 'title', case when w.status = 'returned' then 'Withdrawal returned' else 'Withdrawal to UPI' end,
      'meta', private.day_month(w.created_at) || ' · ' || w.ref, 'atMs', private.hustle_ms(w.created_at), 'amountPaise', -w.amount_paise, 'status', w.status, 'earningId', null)
    from public.withdrawals w where w.student_id = uid and p_filter in ('all', 'withdrawals')) r), '[]'::jsonb);
end $$;

create function public.hustle_get_tax_summary() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle();
begin
  perform private.settle(uid);
  return (select jsonb_build_object('fy', private.fy(now()), 'tdsDeductedPaise', coalesce(sum(tds_paise), 0),
      'certificateIssued', coalesce(bool_or(certificate_issued_at is not null and tds_paise > 0), false), 'note', 'Form 16A')
    from public.tds_entries where student_id = uid and fy = private.fy(now()));
end $$;

-- ---------------------------------------------------------------------------
-- Fees (B6). Any signed-in student: it is arithmetic, with no Hustle data behind it except their own total.
-- ---------------------------------------------------------------------------
create function public.hustle_fee_calc_options() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_user(); life bigint;
begin
  perform private.settle(uid);
  life := private.lifetime_earned(uid);
  return jsonb_build_object(
    'levels', jsonb_build_array(
      jsonb_build_object('key', 'first', 'label', 'First gig', 'lifetimePaise', 0),
      jsonb_build_object('key', 'earned', 'label', private.rupees(life) || ' earned', 'lifetimePaise', life),
      jsonb_build_object('key', 'pro', 'label', '₹25,000+ earned', 'lifetimePaise', 2500000)),
    'rules', jsonb_build_array(
      jsonb_build_object('label', 'Paid gig (fixed or day rate)', 'value', '5%'),
      jsonb_build_object('label', 'After ₹25,000 lifetime earnings', 'value', '3%'),
      jsonb_build_object('label', 'Club-published paid gig', 'value', '2.5%'),
      jsonb_build_object('label', 'Referral or commission gig', 'value', '0%'),
      jsonb_build_object('label', 'Your first ₹1,000 ever', 'value', '0%'),
      jsonb_build_object('label', 'Volunteer, certificate or XP task', 'value', '0%'),
      jsonb_build_object('label', 'Most you’ll pay on one gig', 'value', '₹1,000 + GST'),
      jsonb_build_object('label', 'Payout to UPI · standard / instant', 'value', 'free / ₹15')),
    'defaultPayPaise', 120000);
end $$;

create function public.hustle_calculate_take_home(p_pay_paise bigint, p_kind text, p_lifetime_paise bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare th record;
begin
  perform private.require_user();
  if p_pay_paise > 100000000000 or p_lifetime_paise > 100000000000 then raise exception 'invalid_amount' using errcode = 'P0001'; end if;
  select * into th from private.take_home(p_pay_paise, p_kind, p_lifetime_paise);
  return private.take_json(p_pay_paise, th.fee_rate_bp, th.waived_paise, th.fee_paise, th.gst_paise, th.take_home_paise)
    || jsonb_build_object('capped', th.fee_paise = 100000 and round((p_pay_paise - th.waived_paise) * th.fee_rate_bp / 10000.0) > 100000);
end $$;

-- ---------------------------------------------------------------------------
-- Swap (Q1-Q3). No payments. Own campus only. Real names.
-- ---------------------------------------------------------------------------
create function private.listing_view(l public.listings, uid uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', l.id, 'seed', l.seed, 'title', l.title, 'pricePaise', l.price_paise, 'negotiable', l.negotiable, 'condition', l.condition,
    'category', l.category, 'glyph', upper(left(l.category, 4)), 'description', l.description, 'sellerId', l.seller_id,
    'sellerName', coalesce(case when array_length(n.w, 1) > 1 then n.w[1] || ' ' || upper(left(n.w[array_length(n.w, 1)], 1)) || '.' else n.w[1] end, 'Student'),
    'sellerInitials', coalesce(upper(left(n.w[1], 1) || coalesce(left(n.w[2], 1), '')), 'S'),
    'sellerLine', coalesce(p.year || ' yr', ''),
    'swapsDone', (select count(*) from public.listings s where s.seller_id = l.seller_id and s.sold_at is not null),
    'postedAtMs', private.hustle_ms(l.created_at), 'sold', l.sold_at is not null, 'mine', l.seller_id = uid, 'photoCount', l.photo_count)
  from (select 1) x
  left join public.profiles p on p.user_id = l.seller_id
  left join lateral (select regexp_split_to_array(btrim(p.name), '\s+') as w) n on true
$$;

create function private.visible_listing(l public.listings, uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select l.campus_id = private.my_campus() and (l.seller_id = uid or (l.removed_at is null and not private.blocked_between(uid, l.seller_id)
    and private.restriction(l.seller_id) not in ('banned', 'removed')))
$$;

create function public.hustle_list_listings(p_category text default 'All') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle();
begin
  return coalesce((select jsonb_agg(private.listing_view(l, uid) order by l.created_at desc, l.id)
    from public.listings l where l.sold_at is null and l.removed_at is null and private.visible_listing(l, uid)
      and (p_category = 'All' or l.category = p_category)), '[]'::jsonb);
end $$;

create function public.hustle_get_listing(p_listing uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle(); l public.listings;
begin
  select * into l from public.listings where id = p_listing;
  if l.id is null or not private.visible_listing(l, uid) then raise exception 'not_found' using errcode = 'P0001'; end if;
  return private.listing_view(l, uid);
end $$;

-- Same keyword screen as packages/core/src/swap.ts.
create function private.banned_listing(p_text text) returns text
language sql immutable set search_path = '' as $$
  select case
    when p_text ~* '\y(gun|guns|pistol|revolver|rifle|knife|knives|dagger|sword|ammo|ammunition|explosive|firearm|air ?gun|pepper spray|taser)\y' then 'weapons'
    when p_text ~* '\y(medicine|medicines|tablet|tablets|capsule|capsules|pills?|prescription|syrup|antibiotic|painkiller|steroid|inhaler|drugs?)\y' then 'medicines'
    when p_text ~* '\y(exam|paper|question paper|answer key|leaked|leak)\y.*\y(notes|paper|answers?|key)\y|\y(notes|answers?)\y.*\y(for|before)\y.*\y(exam|internals?|semester)\y|\yleaked\y' then 'exam_notes'
  end
$$;

create function public.hustle_create_listing(p_title text, p_price_paise bigint, p_negotiable boolean, p_condition text, p_category text, p_description text, p_photo_count integer) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle(); t text := btrim(coalesce(p_title, '')); d text := btrim(coalesce(p_description, '')); why text; l public.listings;
begin
  perform private.require_poster();
  if not exists (select 1 from public.profiles where user_id = uid) then raise exception 'profile_required' using errcode = 'P0001'; end if;
  if char_length(t) not between 3 and 100 or char_length(d) > 1000 or p_price_paise is null or p_price_paise not between 0 and 100000000
     or p_condition is null or p_condition not in ('New', 'Like new', 'Good', 'Used') or p_category is null or p_category not in ('Books', 'Gear', 'Rides', 'Hostel')
     or coalesce(p_photo_count, 0) not between 0 and 5 then
    raise exception 'invalid_listing' using errcode = 'P0001';
  end if;
  why := private.banned_listing(t || ' ' || d);
  if why is not null then raise exception 'banned_item' using errcode = 'P0001', hint = why; end if;
  insert into public.listings (campus_id, seller_id, title, price_paise, negotiable, condition, category, description, photo_count)
  values (private.my_campus(), uid, t, p_price_paise, coalesce(p_negotiable, false), p_condition, p_category, d, coalesce(p_photo_count, 0))
  returning * into l;
  return private.listing_view(l, uid);
end $$;

create function public.hustle_mark_listing_sold(p_listing uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle(); l public.listings;
begin
  update public.listings set sold_at = coalesce(sold_at, now()) where id = p_listing and seller_id = uid returning * into l;
  if l.id is null then raise exception 'not_found' using errcode = 'P0001'; end if;
  return private.listing_view(l, uid);
end $$;

-- ---------------------------------------------------------------------------
-- Portfolio (P4). Never shows money.
-- ---------------------------------------------------------------------------
create function public.hustle_get_portfolio() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle(); p public.profiles; n text[]; work_ jsonb;
begin
  perform private.settle(uid);
  select * into p from public.profiles where user_id = uid;
  n := regexp_split_to_array(btrim(coalesce(p.name, 'Student')), '\s+');
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'by', g.payer_name, 'title', g.title) order by a.applied_at desc), '[]'::jsonb) into work_
  from public.applications a join public.gigs g on g.id = a.gig_id where a.student_id = uid and a.status in ('approved', 'paid');
  return jsonb_build_object('name', coalesce(p.name, 'Student'), 'initials', upper(left(n[1], 1) || coalesce(left(n[2], 1), '')),
    'line', concat_ws(' · ', p.degree, p.dept, p.year || ' yr'), 'verified', private.is_verified(), 'payoutDone', private.payout_ready(uid),
    'gigsApproved', jsonb_array_length(work_), 'payerRating', null, 'onTimePct', null, 'skills', '[]'::jsonb, 'work', work_,
    'publicLink', coalesce((select public_link from public.portfolio_settings where user_id = uid), false), 'publicUrl', 'bunk3d.in/w/' || coalesce(p.username, ''));
end $$;

create function public.hustle_set_portfolio_public(p_on boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare uid uuid := private.require_hustle();
begin
  insert into public.portfolio_settings (user_id, public_link) values (uid, coalesce(p_on, false))
  on conflict (user_id) do update set public_link = excluded.public_link;
  return public.hustle_get_portfolio();
end $$;

-- ---------------------------------------------------------------------------
-- Server only (service_role): escrow, penny drop, payout provider results, scheduled tick, TDS filing.
-- ---------------------------------------------------------------------------
-- Money received into a gig's escrow. p_source: 'bank' (brand or club paid in) or 'club' (from the club's balance).
create function public.hustle_fund_escrow(p_gig uuid, p_paise bigint, p_source text default 'bank') returns uuid
language plpgsql security definer set search_path = '' as $$
declare g public.gigs;
begin
  select * into g from public.gigs where id = p_gig;
  if g.id is null or p_paise is null or p_paise <= 0 or p_source not in ('bank', 'club') or (p_source = 'club' and g.club_id is null) then
    raise exception 'invalid_amount' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('escrow:' || g.id::text, 0));
  if p_source = 'club' then
    if (select coalesce(sum(credit_paise - debit_paise), 0) from public.ledger_entries where account = 'club_balance' and owner_id = g.club_id::text) < p_paise then
      raise exception 'insufficient_balance' using errcode = 'P0001';
    end if;
  end if;
  return private.post_txn('Fund escrow', jsonb_build_array(
    jsonb_build_object('a', case when p_source = 'club' then 'club_balance' else 'bank' end, 'o', case when p_source = 'club' then g.club_id end, 'd', p_paise),
    jsonb_build_object('a', 'escrow', 'o', g.id, 'c', p_paise)));
end $$;

-- The payer's payment bounced or was charged back before the student withdrew: undo the release and refund the fee.
create function public.hustle_reverse_release(p_earning uuid, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare e public.earnings; inv public.gst_invoices;
begin
  select * into e from public.earnings where id = p_earning;
  if e.id is null then raise exception 'not_found' using errcode = 'P0001'; end if;
  perform pg_advisory_xact_lock(hashtextextended('hustle:' || e.student_id::text, 0));
  select * into e from public.earnings where id = p_earning for update;
  if e.stage <> 'payable' or e.withdrawn_paise > 0 or e.release_txn is null then raise exception 'not_in_state' using errcode = 'P0001'; end if;
  perform private.reverse_txn(e.release_txn, 'Reverse ' || e.ref || ': ' || coalesce(p_reason, 'payment reversed'));
  for inv in select * from public.gst_invoices i where i.earning_id = e.id and i.credit_note_for is null
      and not exists (select 1 from public.gst_invoices c where c.credit_note_for = i.id) loop
    perform private.issue_invoice(inv.kind, inv.taxable_paise, inv.gst_paise, inv.student_id, e.id, null, inv.id);
  end loop;
  insert into public.tds_entries (student_id, earning_id, fy, gross_paise, tds_paise) values (e.student_id, e.id, private.fy(now()), -e.gross_paise, -e.tds_paise);
  update public.earnings set stage = 'approved', payable_at = null, release_txn = null where id = e.id;
  perform private.audit('earning.reverse', 'earning', e.id::text, jsonb_build_object('reason', p_reason));
end $$;

create function public.hustle_confirm_penny_drop(p_user uuid, p_upi text, p_ok boolean, p_ref text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.payout_methods set upi_verified_at = case when p_ok then now() end, penny_ref = p_ref,
    upi_id = case when p_ok then upi_id end, updated_at = now()
  where user_id = p_user and upi_id = p_upi and upi_verified_at is null;
  if not found then raise exception 'not_in_state' using errcode = 'P0001'; end if;
end $$;

create function public.hustle_mark_pan_name_verified(p_user uuid) returns void
language sql security definer set search_path = '' as $$
  update public.payout_methods set pan_name_verified_at = now() where user_id = p_user and pan_masked is not null
$$;

-- For TDS filing (Form 26Q / 16A) only. Every read is audited.
create function public.hustle_payout_pan(p_user uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare k text; r text;
begin
  select decrypted_secret into k from vault.decrypted_secrets where name = 'hustle_pan_key';
  select extensions.pgp_sym_decrypt(pan_enc, k) into r from private.pan_vault where user_id = p_user;
  perform private.audit('payout.pan.read', 'user', p_user::text);
  return r;
end $$;

create function public.hustle_payout_queue() returns table (withdrawal_id uuid, student_id uuid, upi_id text, receive_paise bigint, speed text, created_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select id, student_id, upi_id, receive_paise, speed, created_at from public.withdrawals where status = 'processing' and sent_at is null order by created_at
$$;

create function public.hustle_payout_mark_sent(p_withdrawal uuid, p_provider_ref text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.withdrawals set sent_at = coalesce(sent_at, now()), provider_ref = coalesce(provider_ref, p_provider_ref)
  where id = p_withdrawal and status = 'processing';
  if not found then raise exception 'not_in_state' using errcode = 'P0001'; end if;
end $$;

-- The payout provider's final word. 'paid' posts the ledger; 'returned' puts the money back into Payable. Idempotent.
create function public.hustle_payout_set_status(p_withdrawal uuid, p_status text, p_provider_ref text default null, p_note text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare w public.withdrawals; al record;
begin
  if p_status not in ('paid', 'returned') then raise exception 'not_in_state' using errcode = 'P0001'; end if;
  select * into w from public.withdrawals where id = p_withdrawal;
  if w.id is null then raise exception 'not_found' using errcode = 'P0001'; end if;
  perform pg_advisory_xact_lock(hashtextextended('hustle:' || w.student_id::text, 0));
  select * into w from public.withdrawals where id = p_withdrawal for update;
  if w.status = p_status then return; end if;
  if w.status <> 'processing' then raise exception 'not_in_state' using errcode = 'P0001'; end if;
  update public.withdrawals set status = p_status, settled_at = now(), provider_ref = coalesce(p_provider_ref, provider_ref),
    note = case when p_status = 'returned' then coalesce(p_note, 'The bank returned it. The money is back in Payable.') end
  where id = w.id;
  if p_status = 'paid' then
    -- The Rs 15 instant fee is the total the student pays, treated as GST-inclusive: Rs 12.71 + Rs 2.29.
    perform private.post_txn('Payout ' || w.ref, jsonb_build_array(
      jsonb_build_object('a', 'student_payable', 'o', w.student_id, 'd', w.amount_paise),
      jsonb_build_object('a', 'bank', 'c', w.receive_paise),
      jsonb_build_object('a', 'instant_fee', 'o', w.student_id, 'c', case when w.fee_paise > 0 then 1271 else 0 end),
      jsonb_build_object('a', 'gst_payable', 'o', w.student_id, 'c', case when w.fee_paise > 0 then 229 else 0 end)));
    if w.fee_paise > 0 then perform private.issue_invoice('instant_fee', 1271, 229, w.student_id, null, w.id); end if;
    for al in select a.earning_id from public.withdrawal_allocations a where a.withdrawal_id = w.id loop
      update public.earnings e set stage = 'paid', paid_at = now()
      where e.id = al.earning_id and e.stage = 'processing' and e.withdrawn_paise >= e.net_paise
        and not exists (select 1 from public.withdrawal_allocations x join public.withdrawals y on y.id = x.withdrawal_id
                        where x.earning_id = e.id and y.status = 'processing');
      update public.applications ap set status = 'paid', paid_at = now()
      from public.earnings e where e.id = al.earning_id and e.stage = 'paid' and ap.id = e.application_id and ap.status = 'approved';
    end loop;
  else
    for al in select a.earning_id, a.paise from public.withdrawal_allocations a where a.withdrawal_id = w.id loop
      update public.earnings set withdrawn_paise = withdrawn_paise - al.paise, stage = 'payable', processing_at = null where id = al.earning_id;
    end loop;
  end if;
end $$;

create function public.hustle_mark_tds_certificate_issued(p_user uuid, p_fy text) returns void
language sql security definer set search_path = '' as $$
  update public.tds_entries set certificate_issued_at = coalesce(certificate_issued_at, now()) where student_id = p_user and fy = p_fy
$$;

-- Scheduled job: apply the time rules for every student who has something due. Reads apply them too.
create function public.hustle_earnings_tick() returns integer
language plpgsql security definer set search_path = '' as $$
declare s uuid; n integer := 0;
begin
  for s in
    select student_id from public.applications where status = 'in_review' and submitted_at <= now() - interval '3 days'
    union select student_id from public.earnings where (stage = 'pending' and hold_ends_at <= now()) or stage = 'approved'
    order by 1
  loop
    perform private.settle(s);
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------------------
-- Grants. Everything not listed here stays server only.
-- ---------------------------------------------------------------------------
grant execute on function
  public.hustle_list_gigs(text), public.hustle_get_gig(uuid), public.hustle_toggle_save_gig(uuid), public.hustle_preview_application(uuid),
  public.hustle_apply(uuid, text, text[], text, boolean), public.hustle_list_work(text), public.hustle_work_counts(), public.hustle_get_workspace(uuid),
  public.hustle_toggle_milestone(uuid, integer), public.hustle_get_proof(uuid), public.hustle_save_proof_draft(uuid, text, jsonb),
  public.hustle_submit_proof(uuid, text, jsonb), public.hustle_get_dispute(uuid), public.hustle_open_dispute(uuid),
  public.hustle_add_dispute_evidence(uuid, text, text[]), public.hustle_publisher_applications(uuid), public.hustle_publisher_set_application(uuid, text),
  public.hustle_publisher_review(uuid, text, text), public.hustle_ops_decide_dispute(uuid, bigint, text), public.hustle_get_bag(), public.hustle_get_earning(uuid),
  public.hustle_get_payout_setup(), public.hustle_verify_pan(text), public.hustle_start_upi(text), public.hustle_agree_payout_consent(),
  public.hustle_get_withdraw_options(), public.hustle_quote_withdrawal(bigint, text), public.hustle_withdraw(bigint, text, text),
  public.hustle_get_withdrawal(uuid), public.hustle_list_history(text), public.hustle_get_tax_summary(), public.hustle_fee_calc_options(),
  public.hustle_calculate_take_home(bigint, text, bigint), public.hustle_list_listings(text), public.hustle_get_listing(uuid),
  public.hustle_create_listing(text, bigint, boolean, text, text, text, integer), public.hustle_mark_listing_sold(uuid),
  public.hustle_get_portfolio(), public.hustle_set_portfolio_public(boolean)
to authenticated;
grant execute on function
  public.hustle_fund_escrow(uuid, bigint, text), public.hustle_reverse_release(uuid, text), public.hustle_confirm_penny_drop(uuid, text, boolean, text),
  public.hustle_mark_pan_name_verified(uuid), public.hustle_payout_pan(uuid), public.hustle_payout_queue(), public.hustle_payout_mark_sent(uuid, text),
  public.hustle_payout_set_status(uuid, text, text, text), public.hustle_mark_tds_certificate_issued(uuid, text), public.hustle_earnings_tick()
to service_role;
