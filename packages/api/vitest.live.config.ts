import { defineConfig } from 'vitest/config';

// Live tests talk to the staging Supabase project. Run through packages/db/live.mjs, which supplies the keys.
export default defineConfig({ test: { include: ['test-live/**/*.live.ts'], testTimeout: 60_000, hookTimeout: 60_000, fileParallelism: false } });
