-- Reporting a direct message or message request: the reported person is the other participant, and only
-- if the reporter is actually in that chat (so nobody can aim a report at strangers by guessing ids).
-- Same result as before for every other kind.
create or replace function private.report_target(p_kind text, p_id text) returns table (author_id uuid, campus_id uuid, anon boolean)
language sql stable security definer set search_path = '' as $$
  select p.author_id, p.author_campus_id, p.is_anon from public.posts p where p_kind = 'post' and p.id = private.as_uuid(p_id)
  union all
  select c.author_id, p.author_campus_id, private.comment_is_anon(c) from public.comments c join public.posts p on p.id = c.post_id
    where p_kind = 'comment' and c.id = private.as_uuid(p_id)
  union all
  select s.author_id, s.campus_id, false from public.stories s where p_kind = 'story' and s.id = private.as_uuid(p_id)
  union all
  select u.id, u.campus_id, false from public.users u where p_kind = 'user' and u.id = private.as_uuid(p_id)
  union all
  select u.id, u.campus_id, false
  from public.dm_chats d
  join public.users u on u.id = case when d.user_low = (select auth.uid()) then d.user_high else d.user_low end
  where p_kind = 'dm' and d.id = private.as_uuid(p_id) and (select auth.uid()) in (d.user_low, d.user_high)
$$;
