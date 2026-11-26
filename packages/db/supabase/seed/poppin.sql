-- STAGING SEED for Poppin'. Obviously fake, flagged seed = true, safe to run twice. Never run against production.
-- Needs the 'atria' campus and its clubs from supabase/seed.sql. No tickets, teams or certificates (they need accounts).
-- Dates are set relative to the first run; delete the seed events and run again to refresh them.
insert into public.events (id, campus_id, host_club_id, host_name, title, category, description, rules, venue,
  starts_at, ends_at, doors_at, rsvp_by, capacity, price_paise, team_event, tint, results_published_at, results_of_teams, seed)
select v.id::uuid, c.id,
  (select cl.id from public.clubs cl where cl.campus_id = c.id and cl.slug = v.club),
  v.host, v.title, v.category, 'Sample event for testing. It is not real.', v.rules, v.venue,
  d.start, d.start + v.length, d.start - interval '30 minutes', d.start - interval '1 day', v.capacity, v.price, v.team, v.tint,
  case when v.days < 0 then now() end, case when v.days < 0 then 3 end, true
from public.campuses c
cross join (values
  ('5eed0000-0000-4000-8000-0000000e0001', 'gdg', 'GDG Atria', 'Sample: Hack the Canteen 2.0', 'Tech', 'Teams of 2 to 4.', 'Tech Lab 2', 2, 18, interval '12 hours', 120, null::bigint, true, 'lime'),
  ('5eed0000-0000-4000-8000-0000000e0002', null, 'Cultural Committee (sample)', 'Sample: Atria Fest, Night 1', 'Fest', 'College ID at the gate.', 'Central Quad', 9, 17, interval '6 hours', 500, 19900::bigint, false, 'violet'),
  ('5eed0000-0000-4000-8000-0000000e0003', 'cubs', 'CUBS Sports', 'Sample: 7-a-side Football Cup', 'Sports', 'Fair play.', 'Main Grounds', 10, 16, interval '4 hours', 200, null::bigint, false, 'sky'),
  ('5eed0000-0000-4000-8000-0000000e0004', null, 'Design Club (sample)', 'Sample: Figma for Beginners', 'Workshop', 'Bring a laptop.', 'Seminar Hall 1', 14, 15, interval '2 hours', 60, null::bigint, false, 'pink'),
  ('5eed0000-0000-4000-8000-0000000e0005', 'gdg', 'GDG Atria', 'Sample: Hack the Canteen', 'Tech', 'Code of conduct applies.', 'Tech Lab 2', -9, 18, interval '12 hours', 120, null::bigint, true, 'lime')
) as v(id, club, host, title, category, rules, venue, days, hour, length, capacity, price, team, tint)
cross join lateral (select (date_trunc('day', now() at time zone 'Asia/Kolkata') + make_interval(days => v.days, hours => v.hour)) at time zone 'Asia/Kolkata' as start) d
where c.slug = 'atria' and c.seed
on conflict (id) do nothing;

insert into public.event_placements (event_id, position, place, team_name, members_label)
select e.id, v.n, v.n, v.team, 'Sample team'
from public.events e
cross join (values (1, 'Sample Team A'), (2, 'Sample Team B'), (3, 'Sample Team C')) as v(n, team)
where e.id = '5eed0000-0000-4000-8000-0000000e0005' and e.seed
on conflict (event_id, position) do nothing;
