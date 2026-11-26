#!/usr/bin/env node
// Runs the live adapter tests against the linked staging project. Keys are read from the Supabase CLI into the
// child process environment only: nothing is printed or written to disk.
import { execFileSync, spawnSync } from 'node:child_process';
import { readFileSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const ref = readFileSync(join(here, 'supabase/.temp/project-ref'), 'utf8').trim();
const raw = execFileSync('supabase', ['projects', 'api-keys', '--project-ref', ref, '-o', 'json'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] });
const keys = JSON.parse(raw.slice(raw.indexOf('['), raw.lastIndexOf(']') + 1));
const pick = (name) => keys.find((k) => k.name === name || k.id === name)?.api_key;
const env = { ...process.env, SUPABASE_URL: `https://${ref}.supabase.co`, SUPABASE_ANON_KEY: pick('anon'), SUPABASE_SERVICE_ROLE_KEY: pick('service_role') };
if (!env.SUPABASE_ANON_KEY || !env.SUPABASE_SERVICE_ROLE_KEY) { console.error('Could not read keys from the Supabase CLI. Run `supabase login` and `supabase link`.'); process.exit(2); }
const r = spawnSync('pnpm', ['exec', 'vitest', 'run', '--config', 'vitest.live.config.ts'], { cwd: join(here, '../api'), env, stdio: 'inherit' });
process.exit(r.status ?? 1);
