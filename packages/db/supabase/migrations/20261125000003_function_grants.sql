-- Postgres lets PUBLIC run any new function. Remove that everywhere and grant back only what is intended.
alter default privileges for role postgres revoke execute on functions from public;
alter default privileges for role postgres in schema public revoke execute on functions from public, anon, authenticated;
alter default privileges for role postgres in schema private revoke execute on functions from public, anon, authenticated;

revoke execute on all functions in schema public from public, anon, authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;

-- Student-facing functions (signed-in only).
grant execute on function
  public.select_campus(uuid), public.request_waitlist(text), public.is_username_free(text),
  public.save_profile(text, text, text, text, text, text), public.save_interests(text[], text[]),
  public.list_my_campus_clubs(), public.set_club_membership(uuid, boolean), public.set_follow_notices(boolean),
  public.accept_guidelines(), public.submit_id_verification(text), public.verify_email_code(text),
  public.ops_decide_verification(uuid, boolean, text)
to authenticated;

-- Helpers that row level security policies call while running as the signed-in user.
grant execute on function private.my_campus(), private.is_verified(), private.staff_role(), private.is_ops() to authenticated;

-- The trusted server role may run everything (Edge Functions).
grant execute on all functions in schema public to service_role;
grant execute on all functions in schema private to service_role;
alter default privileges for role postgres in schema public grant execute on functions to service_role;
alter default privileges for role postgres in schema private grant execute on functions to service_role;
