#!/usr/bin/env node
// Runs every tests/NNN_*.sql against the linked Supabase project. Each script is wrapped with the
// helpers and ends in an exception, so the database is always rolled back. Needs `supabase link`.
import { readdirSync, readFileSync, writeFileSync, mkdtempSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const dir = join(here, 'tests');
const helpers = readFileSync(join(dir, '_helpers.sql'), 'utf8');
// Usage: node run.mjs [name-filter] [--with supabase/migrations/x.sql,supabase/migrations/y.sql]
// --with runs migrations that are NOT applied yet inside the same rolled-back script, so they can be developed
// and tested against staging without changing it. List them in apply order, including any unapplied dependencies.
const args = process.argv.slice(2);
const w = args.indexOf('--with');
const withFiles = w >= 0 ? args.splice(w, 2)[1].split(',').filter(Boolean) : [];
const only = args[0];
// Migrations run as `postgres`, the same owner `supabase db push` uses, so default privileges match a real apply.
const pending = withFiles.length ? 'set role postgres;\n' + withFiles.map((m) => readFileSync(join(here, m), 'utf8')).join('\n') + '\nreset role;\n' : '';
// Last line of every script: even a test that forgets t.finish() can never commit.
const guard = "\ndo $guard$ begin raise exception 'TESTS_NOT_FINISHED'; end $guard$;\n";
const files = readdirSync(dir).filter((f) => /^\d+_.*\.sql$/.test(f) && (!only || f.includes(only))).sort();
const tmp = mkdtempSync(join(tmpdir(), 'bunk3d-dbtest-'));
let bad = 0;

for (const f of files) {
  const file = join(tmp, f);
  writeFileSync(file, pending + helpers + '\n' + readFileSync(join(dir, f), 'utf8') + guard);
  let out = '';
  try {
    out = execFileSync('supabase', ['db', 'query', '--linked', '-f', file], { cwd: here, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  } catch (e) {
    out = `${e.stdout ?? ''}${e.stderr ?? ''}`;
  }
  const done = out.match(/TESTS_DONE passed=(\d+)/);
  const failed = out.match(/TESTS_FAILED \((\d+) of (\d+)\): ([^"\\]*)/);
  if (done) console.log(`PASS  ${f}  (${done[1]} checks)`);
  else if (failed) { bad++; console.log(`FAIL  ${f}  (${failed[1]} of ${failed[2]} checks failed)\n      ${failed[3].split(' | ').join('\n      ')}`); }
  else { bad++; console.log(`ERROR ${f}\n${out.split('\n').filter((l) => !/new version|recommend|Initialising|Connecting/.test(l)).join('\n').slice(0, 1500)}`); }
}
process.exit(bad ? 1 : 0);
