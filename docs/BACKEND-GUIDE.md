# Backend build guide (read after CLAUDE.md)

We are replacing the mock, one domain at a time, with Supabase: schema + Row Level Security + database functions + an adapter that implements the **same contract** (`packages/api/src/contract/<domain>.ts`). Several people work in parallel, so stay inside your files.

## Read first
`CLAUDE.md`, `HANDOFF.md` (sections 4, 5, 6), your domain's contract, your mock (`packages/api/src/mock/<domain>.ts` and its seed: it is the behavioural reference), its tests (`packages/api/test/<domain>.test.ts`), the rules in `packages/core`, and the existing migrations in `packages/db/supabase/migrations/` (follow their style).

## Files you own (create these only)
- `packages/db/supabase/migrations/<your assigned file name>.sql` (one or more, using your assigned timestamp prefix)
- `packages/db/tests/<your assigned number>_<domain>.sql`
- `packages/db/supabase/seed/<domain>.sql` (optional staging seed: obviously fake, idempotent, rows flagged `seed`; only data that needs no user accounts)
- `packages/db/supabase/functions/<name>/index.ts` (only if an Edge Function is truly needed; do NOT deploy)
- `packages/api/src/supabase/<domain>.ts` exporting `createSupabase<Domain>(deps: AdapterDeps): <Domain>Api` (use `common.ts`)
- `packages/api/test-live/<domain>.live.ts` (live test, written but run by the lead after apply)
Do NOT edit: applied migrations, `supabase/hybrid.ts`, `supabase/index.ts`, `identity.ts`, `common.ts`, mock files, `run.mjs`, `_helpers.sql`, other domains' files. If you need a contract or screen change, make the smallest possible change to your own domain's contract + mock + screens and report it; prefer not to.

## Hard rules for SQL
- **Never run `supabase db push`, `db reset`, or any statement that changes the staging database outside a test script.** The lead applies migrations. You develop and test with: `cd packages/db && node run.mjs <your number> --with supabase/migrations/<your files>.sql` which runs your unapplied migration inside the same script as your test and always rolls back. If another unapplied migration of yours is a dependency, list all in order. If you get a lock timeout or deadlock because others are testing at the same time, wait and retry.
- Row Level Security on EVERY table (a test checks it). Clients get `select` grants only where a policy allows; no direct insert/update/delete grants. All writes go through `security definer` functions with `set search_path = ''` and fully qualified names.
- New tables and functions start with no client access. Grant each function explicitly (`grant execute on function ... to authenticated`); server-only functions go to `service_role` only (which already gets everything by default).
- Internal helpers go in schema `private`. A helper used inside a RLS policy needs `grant execute ... to authenticated`.
- Existing helpers (use them): `private.require_user()`, `private.require_poster()` (raises `verify_required` / `restricted`), `private.can_post()`, `private.my_campus()`, `private.is_verified()`, `private.my_wave()`, `private.is_mod()`, `private.is_ops()`, `private.staff_role()`, `private.blocked_between(a,b)`, `private.restriction(uid)`, `private.active_strikes(uid)`, `private.audit(action, kind, id, detail)`, `private.take_home(pay_paise, kind, lifetime_paise)`, `private.price_ticket(price_paise, qty)`. Tables: `campuses, users, profiles, clubs, club_members, staff_members, strikes, blocks, reports, campus_mods, audit_log, verifications`. You may add columns to shared tables (`alter table ... add column`) in your migration; report which.
- Rows are campus-scoped unless the feature is cross-campus. Blocked people must not see each other's content. Anonymous authorship must be unreadable by every client, including the author's campus, mods and college admins: keep `author_id` out of the client-readable columns (column grants or read only through functions) and test it.
- All money is integer paise, computed in the database only. The client never sends an amount that is trusted.
- Never rank people. Karma stays private. Exact location is never stored where another user can read it.
- Raise short error codes (`raise exception 'verify_required' using errcode = 'P0001'`) matching the strings the mock throws, so screens behave the same.
- Storage: create private buckets with insert-into-own-folder policies; reads via policies that mirror the content's visibility (signed URLs in the adapter).
- Time rules (holds, expiries, auto-approve) must be correct at read time even if no scheduled job has run; add a function a job can call as well.

## Tests (required)
SQL test: one `do $$ ... $$` block, ends with `perform t.finish();`. Helpers in `tests/_helpers.sql`: `t.ok(name, cond)`, `t.denied(name, sql, sqlstate)`, `t.val(sql)`, `t.as_user(uid)`, `t.as_anon()`, `t.as_service()`, `t.as_admin()`. Create your own fixtures with ids prefixed with your assigned hex so parallel runs never collide (campus ids, user ids, slugs). Do not assume tables are empty (staging has seed rows). `$$` cannot be nested: use `''` quoting inside. Cover, for every table: who can read, who cannot, direct writes denied, anon denied; plus every business rule (see CLAUDE.md section 4) including the failure paths. Look at `001_identity.sql` for style.
Live test (`test-live/<domain>.live.ts`): same style as `identity.live.ts` (creates its own users via the admin API, deletes everything it made, including storage objects). Write it, typecheck it, do not run it.

## Adapter
Implement every contract method with the same return shapes and error codes as the mock. `seed` flags only on seed rows. Never compute money, eligibility or visibility in the adapter: that is the database's job. Prefer one function returning the screen's data over many round trips. `subscribe()` methods: use Supabase Realtime (`postgres_changes`, add the table to the `supabase_realtime` publication; RLS applies) and return an unsubscribe function. Methods that exist only for web consoles (`host.*`, `admin*`) must be implemented too, authorised by `staff_members` (and club role) in the database.
Typecheck with `pnpm --filter @bunk3d/api typecheck` (others' in-progress files may error; fix only yours).

## Report back
Files created; every contract method implemented or not (and why); tables and policies in one line each; tests and their pass counts; columns added to shared tables; anything that needs the lead (secrets, scheduled jobs, deploys, dashboard settings); behaviour that differs from the mock; questions for the owner. Be exact about what you did not do or could not verify.
