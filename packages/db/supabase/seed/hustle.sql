-- STAGING SEED for The Hustle. Obviously fake gigs, flagged seed = true. Never run against production.
-- Needs no user accounts. Idempotent. No escrow, earnings or Swap listings (those need real accounts or money).
-- The gigs show only on campuses at wave 3 or later; this file does not change any campus wave.
insert into public.brands (id, name, short, label, verified, seed) values
  ('5eed0500-0000-4000-8000-000000000001', 'Acme Rides (sample)', 'ACM', 'brand collab', true, true),
  ('5eed0500-0000-4000-8000-000000000002', 'Zordo Pay (sample)', 'ZRD', 'fintech startup', true, true),
  ('5eed0500-0000-4000-8000-000000000003', 'Example Cafe (sample)', 'EXC', 'local business', true, true)
on conflict (id) do nothing;

insert into public.gigs (id, brand_id, payer_name, payer_short, payer_label, payer_verified, tag, cat, title, chips, due_at, pay_paise, pay_unit, kind,
                         slots_total, sponsored, deliverables, scope_note, milestones, reviewer_name, reviewer_role, availability_question, status, seed)
values
  ('5eed0500-0000-4000-8000-000000000101', '5eed0500-0000-4000-8000-000000000001', 'Acme Rides (sample)', 'ACM', 'brand collab', true, 'featured', 'brand',
   'Sample: campus ambassador, 3 reels + 1 stall day', array['On campus', '6 hrs total'], now() + interval '21 days', 250000, null, 'paid', 10, true,
   array['3 reels (30-45s) about Acme Rides on campus', '1 stall day, 10 to 4', 'Links and screenshots of reach after 48h'], 'Content must carry the #ad label.',
   array['Reel 1', 'Reel 2', 'Reel 3', 'Stall day'], 'Sample Reviewer', 'campus lead', 'Are you available on the day?', 'open', true),
  ('5eed0500-0000-4000-8000-000000000102', '5eed0500-0000-4000-8000-000000000002', 'Zordo Pay (sample)', 'ZRD', 'fintech startup', true, 'referral', 'brand',
   'Sample: refer classmates, paid per validated sign-up', array['Remote', 'Your pace'], now() + interval '12 days', 50000, 'referral', 'referral', null, false,
   array['Share your referral link with classmates', 'A sign-up counts once Zordo validates it'], null,
   array['First validated sign-up'], 'Sample Reviewer', 'growth', null, 'open', true),
  ('5eed0500-0000-4000-8000-000000000103', '5eed0500-0000-4000-8000-000000000003', 'Example Cafe (sample)', 'EXC', 'local business', true, null, 'campus',
   'Sample: weekend menu photo shoot', array['On campus', '3 hrs'], now() + interval '9 days', 150000, null, 'paid', 2, false,
   array['Shoot 12 menu items', 'Deliver 24 edited photos within 2 days'], null,
   array['Shoot', 'Edit and deliver'], 'Sample Reviewer', 'owner', 'Are you available on the day?', 'open', true)
on conflict (id) do nothing;

insert into public.gig_campuses (gig_id, campus_id)
select g.id, c.id from public.gigs g cross join public.campuses c
where g.id::text like '5eed0500-%' and c.slug in ('atria', 'christ')
on conflict do nothing;
