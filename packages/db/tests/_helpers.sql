-- Test helpers. Each test script is prefixed with this file by run.mjs and always ends by raising
-- TESTS_DONE or TESTS_FAILED, which rolls everything back. Nothing a test creates survives.
create schema t;
grant usage on schema t to public;
create table t.results (name text, pass boolean);
grant all on t.results to public;

create function t.ok(p_name text, p_cond boolean) returns void language plpgsql as $$
begin insert into t.results values (p_name, coalesce(p_cond, false)); end $$;

-- Expect running p_sql to fail with p_state (null = any error).
create function t.denied(p_name text, p_sql text, p_state text default null) returns void language plpgsql as $$
declare s text;
begin
  begin
    execute p_sql;
  exception when others then
    get stacked diagnostics s = returned_sqlstate;
    insert into t.results values (p_name, p_state is null or s = p_state);
    return;
  end;
  insert into t.results values (p_name || ' (expected an error, got none)', false);
end $$;

create function t.val(p_sql text) returns text language plpgsql as $$
declare r text;
begin execute p_sql into r; return r; end $$;

create function t.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;
create function t.as_anon() returns void language plpgsql as $$
begin
  reset role;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  execute 'set local role anon';
end $$;
create function t.as_service() returns void language plpgsql as $$
begin
  reset role;
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  execute 'set local role service_role';
end $$;
create function t.as_admin() returns void language plpgsql as $$
begin reset role; end $$;

create function t.finish() returns void language plpgsql as $$
declare failed text; total int;
begin
  perform t.as_admin();
  select count(*) into total from t.results;
  select string_agg(name, ' | ') into failed from t.results where not pass;
  if failed is not null then raise exception 'TESTS_FAILED (% of %): %', (select count(*) from t.results where not pass), total, failed; end if;
  raise exception 'TESTS_DONE passed=%', total;
end $$;

grant execute on all functions in schema t to public;
