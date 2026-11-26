do $$
declare
  c uuid := 'c0000000-0000-0000-0000-0000000006f0';
  a uuid := 'f6000000-0000-0000-0000-000000000001';
  b uuid := 'f6000000-0000-0000-0000-000000000002';
  x uuid := 'f6000000-0000-0000-0000-000000000003';
  chat uuid := 'f6000000-0000-0000-0000-0000000000c1';
begin
  insert into public.campuses (id, slug, short, name, city, verify_method, status) values (c, 'test-i', 'TI', 'Test I', 'Bengaluru', 'id', 'live');
  insert into auth.users (id, aud, role, email) values (a, 'authenticated', 'authenticated', 'i1@x.test'), (b, 'authenticated', 'authenticated', 'i2@x.test'), (x, 'authenticated', 'authenticated', 'i3@x.test');
  update public.users set campus_id = c, verified_status = 'verified' where id in (a, b, x);
  insert into public.dm_chats (id, user_low, user_high, status, requester) values (chat, a, b, 'request', b);

  perform t.as_user(a);
  perform public.safety_report('dm', chat::text, 'harassment', null, true);
  perform t.ok('reporting a message request with block blocks the sender', (select count(*) from public.blocks where blocker_id = a and blocked_id = b) = 1);
  perform t.as_user(x);
  perform public.safety_report('dm', chat::text, 'spam', null, true);
  perform t.ok('someone outside the chat cannot block a participant through it', (select count(*) from public.blocks where blocker_id = x) = 0);
  perform t.as_admin();
  perform t.ok('the report is recorded either way', (select count(*) from public.reports where target_kind = 'dm' and target_id = chat::text) = 2);
  perform t.finish();
end $$;
