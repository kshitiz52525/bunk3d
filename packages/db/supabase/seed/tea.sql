-- STAGING SEED for Tea. Obviously fake, idempotent, flagged seed = true. Never run against production.
-- No posts or stories: they need real user accounts.
insert into public.communities (slug, name, tags, tint, seed) values
  ('placement-2027', 'Placement Season 2027', array['Interview exp', 'OA prep', 'Offers', 'Referrals', 'Rant'], '#D4FF3A', true),
  ('blr-pg-life', 'Bengaluru PG Life', array['Rooms', 'Food', 'Roommates', 'Rant'], '#B49CFF', true),
  ('hackathon-hub', 'Hackathon Hub', array['Teams', 'Ideas', 'Wins', 'Rant'], '#FF6B9A', true)
on conflict (slug) do nothing;

insert into public.official_notices (campus_id, from_name, title, body, urgent, seed)
select c.id, 'Office of Students (seed)', 'SEED · Sample urgent notice', 'Fake notice for testing. Nothing here is real.', true, true
from public.campuses c
where c.slug = 'atria' and not exists (select 1 from public.official_notices n where n.campus_id = c.id and n.seed);
