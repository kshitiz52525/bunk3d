-- STAGING SEED. Obviously fake data, flagged seed = true. Never run against production.
insert into public.campuses (slug, short, name, city, verify_method, email_domains, tint, status, wave, seed) values
  ('atria', 'AU', 'Atria University', 'Bengaluru', 'email', array['atriauniversity.edu.in'], '#D4FF3A', 'live', 1, true),
  ('christ', 'CU', 'Christ University', 'Bengaluru', 'id', '{}', '#B49CFF', 'live', 1, true)
on conflict (slug) do nothing;

insert into public.clubs (campus_id, slug, short, name, category, join_mode, tint, seed)
select c.id, v.slug, v.short, v.name, v.category, v.join_mode, v.tint, true
from public.campuses c
cross join (values
  ('gdg', 'GDG', 'GDG Atria', 'Tech', 'open', '#D4FF3A'),
  ('robotics', 'RBX', 'Robotics Society', 'Tech', 'approval', '#B49CFF'),
  ('ecell', 'E-C', 'E-Cell Atria', 'Startups', 'open', '#FF6B9A'),
  ('cubs', 'CUBS', 'CUBS Sports', 'Sports', 'open', '#5CC8FF')
) as v(slug, short, name, category, join_mode, tint)
where c.slug = 'atria'
on conflict (campus_id, slug) do nothing;

-- STAGING ONLY: Atria runs at wave 3 so wave 2 screens and The Hustle can be tested.
update public.campuses set wave = 3 where slug = 'atria' and seed;
