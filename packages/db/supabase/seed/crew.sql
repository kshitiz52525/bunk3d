-- STAGING SEED for The Crew. Obviously fake, flagged seed = true where the table has the flag, safe to run twice.
-- Only data that needs no user accounts: no members, posts, messages or XP. Never run against production.
update public.clubs c set about = v.about
from (values
  ('gdg', 'SEED: Google Developer Group on campus. Weekly build nights and workshops. Beginners welcome.'),
  ('robotics', 'SEED: Build bots, enter competitions. Members are approved by the leads.'),
  ('ecell', 'SEED: The entrepreneurship cell. Pitch nights and founder talks.'),
  ('cubs', 'SEED: Campus sports club: football cup, cricket nets and fixtures.')
) as v(slug, about), public.campuses ca
where ca.id = c.campus_id and ca.slug = 'atria' and c.slug = v.slug and c.seed and c.about = '';

insert into public.club_channels (club_id, slug, admin_only)
select c.id, 'announcements', true from public.clubs c join public.campuses ca on ca.id = c.campus_id
where ca.slug = 'atria' and c.seed
on conflict (club_id, slug) do nothing;

insert into public.quests (id, scope, campus_id, title, rule, xp, target, ends_at, seed)
select 'c3eed000-0000-0000-0000-000000000001'::uuid, 'campus', ca.id, 'Host a Chai & Code meetup', 'Bring 15+ students. Proof: check-ins + 1 photo.', 500, 15, now() + interval '30 days', true
from public.campuses ca where ca.slug = 'atria'
union all
select 'c3eed000-0000-0000-0000-000000000002'::uuid, 'campus', ca.id, 'Notes drop: 30 PYQs in a week', 'Upload verified PYQs for any subject', 300, null::integer, now() + interval '30 days', true
from public.campuses ca where ca.slug = 'atria'
union all
select 'c3eed000-0000-0000-0000-000000000003'::uuid, 'inter_college', null::uuid, 'Clean-up drive · Bengaluru', '20 members, before/after photos, geotagged', 800, null::integer, now() + interval '45 days', true
on conflict (id) do nothing;
