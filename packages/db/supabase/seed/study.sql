-- STAGING SEED for Study. Obviously fake, flagged seed = true, safe to run twice. Never run against production.
-- Needs the 'atria' campus from supabase/seed.sql. No notes (they need real uploaders and files) and no deadlines
-- (their votes need accounts).
insert into public.subjects (campus_id, code, name, short, sem, branch, tint, seed)
select c.id, v.code, v.name, v.short, 5, 'CSE', v.tint, true
from public.campuses c
cross join (values
  ('CS501', 'Database Management Systems', 'DBMS', 'lime'),
  ('CS502', 'Operating Systems', 'OS', 'violet'),
  ('CS503', 'Computer Networks', 'CN', 'plain'),
  ('CS504', 'Theory of Computation', 'TOC', 'plain'),
  ('CS505', 'Software Engineering', 'SE', 'plain')
) as v(code, name, short, tint)
where c.slug = 'atria' and c.seed
on conflict (campus_id, code) do nothing;

insert into public.timetables (campus_id, branch, name, made_by_label, seed)
select c.id, 'CSE', 'CSE 5A (sample)', 'Seed data', true from public.campuses c where c.slug = 'atria' and c.seed
on conflict (campus_id, name) do nothing;

insert into public.timetable_classes (timetable_id, day, position, starts, ends, subject, subject_id, room, is_lab)
select t.id, d.day, v.position, v.starts, v.ends, v.subject,
  (select s.id from public.subjects s where s.campus_id = t.campus_id and s.code = v.code), v.room, v.is_lab
from public.timetables t
cross join generate_series(0, 5) as d(day)
join (values
  (0, 0, '9:00', '9:55', 'DBMS', 'CS501', 'Room 304', false),
  (0, 1, '10:00', '10:55', 'OS', 'CS502', 'Room 304', false),
  (0, 2, '11:15', '1:00', 'CN Lab', 'CS503', 'Lab 2', true),
  (0, 3, '2:00', '2:55', 'TOC', 'CS504', 'Room 210', false),
  (1, 0, '9:00', '10:55', 'DBMS Lab', 'CS501', 'Lab 4', true),
  (1, 1, '11:15', '12:10', 'CN', 'CS503', 'Room 304', false),
  (1, 2, '2:00', '2:55', 'OS', 'CS502', 'Room 304', false)
) as v(plan, position, starts, ends, subject, code, room, is_lab) on v.plan = d.day % 2
where t.name = 'CSE 5A (sample)' and t.seed
on conflict (timetable_id, day, position) do nothing;
