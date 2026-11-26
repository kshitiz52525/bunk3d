-- STAGING SEED for Discover. Obviously fake places, flagged seed = true. Never run against production.
-- Coordinates are placeholders, not surveyed locations. No votes, headcounts or meetups are invented.
update public.campuses set lat = 13.0612, lng = 77.5845 where slug = 'atria' and seed and lat is null and lng is null;

insert into public.spots (campus_id, slug, name, category, cat_label, lat, lng, tint, hours, price_band, on_campus, busy_label, busy_note, deal_title, seed)
select c.id, v.slug, v.name, v.category, v.cat_label, v.lat, v.lng, v.tint, v.hours, v.price_band, v.on_campus, v.busy_label, v.busy_note, v.deal, true
from public.campuses c
cross join (values
  ('seed-cafe', 'SEED Cafe, Test Road', 'Food', 'Café', 13.0715, 77.5905, '#FFB547', 'seed hours', '₹₹', false, 'Seed', 'seed data, not a real place', 'SEED deal, not a real offer'),
  ('seed-library', 'SEED Library pods', 'Study', 'Study spot', 13.0617, 77.5848, '#5CC8FF', 'seed hours', null, true, 'Seed', 'seed data, not a real place', null),
  ('seed-turf', 'SEED Turf, Test Layout', 'Sports', 'Turf', 13.0868, 77.5927, '#3DDC97', 'seed hours', '₹₹₹', false, 'Seed', 'seed data, not a real place', null),
  ('seed-hangout', 'SEED Hangout, Test Nagar', 'Hangouts', 'Hangout', 12.9784, 77.6408, '#FF6B9A', 'seed hours', '₹₹', false, 'Seed', 'seed data, not a real place', null)
) as v(slug, name, category, cat_label, lat, lng, tint, hours, price_band, on_campus, busy_label, busy_note, deal)
where c.slug = 'atria'
on conflict (campus_id, slug) do nothing;

insert into public.spot_tags (spot_id, label, position)
select s.id, v.label, v.position
from public.spots s join public.campuses c on c.id = s.campus_id and c.slug = 'atria'
join (values
  ('seed-cafe', 'Good wifi', 0), ('seed-cafe', 'Plug points', 1), ('seed-cafe', 'Loud', 2), ('seed-cafe', 'Group-friendly', 3),
  ('seed-library', 'Good wifi', 0), ('seed-library', 'Plug points', 1), ('seed-library', 'Loud', 2), ('seed-library', 'Group-friendly', 3),
  ('seed-turf', 'Floodlights', 0), ('seed-turf', 'Parking', 1), ('seed-turf', 'Group-friendly', 2),
  ('seed-hangout', 'Live music', 0), ('seed-hangout', 'Loud', 1), ('seed-hangout', 'Group-friendly', 2)
) as v(slug, label, position) on v.slug = s.slug
where s.seed
on conflict (spot_id, label) do nothing;
