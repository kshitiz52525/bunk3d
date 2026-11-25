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
const only = process.argv[2];
const files = readdirSync(dir).filter((f) => /^\d+_.*\.sql$/.test(f) && (!only || f.includes(only))).sort();
const tmp = mkdtempSync(join(tmpdir(), 'bunk3d-dbtest-'));
let bad = 0;

for (const f of files) {
  const file = join(tmp, f);
  writeFileSync(file, helpers + '\n' + readFileSync(join(dir, f), 'utf8'));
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
