import type { SupabaseClient } from '@supabase/supabase-js';
import type { BunkApi } from '../contract';
import { createMockApi } from '../mock';
import { createCtx } from '../mock/ctx';
import { createStaff } from '../mock/staff';
import { createIdentity } from '../mock/identity';
import { createSupabaseIdentity, type SupabaseIdentityOptions } from './identity';
import { createTea } from '../mock/tea';
import { createStudy } from '../mock/study';
import { createPoppin } from '../mock/poppin';
import { createCrew } from '../mock/crew';
import { createDm } from '../mock/dm';
import { createDiscover } from '../mock/discover';
import { createYou } from '../mock/you';
import { createSafety } from '../mock/safety';
import { createHustle } from '../mock/hustle';
import { createConsole } from '../mock/console';

export type HybridOptions = Omit<SupabaseIdentityOptions, 'onSession'> & { client: SupabaseClient };

/**
 * Real backend for the domains that have been migrated (identity, onboarding, verification), seed data for the rest.
 * The mock slices read the signed-in user from a shared context, so the real session is mirrored into it.
 * Remove a mock line from here as each domain gets its Supabase adapter.
 */
export function createHybridApi(o: HybridOptions): BunkApi {
  const ctx = createCtx({ persist: false });
  void createMockApi; void createIdentity; // kept importable for tests; the real identity replaces the mock one
  const identity = createSupabaseIdentity({
    ...o,
    onSession: (s, profile) => {
      ctx.profile = profile ? { ...profile } : null;
      ctx.setSession(s);
    },
  });
  return {
    ...identity,
    mode: 'mock', // seed data is still in use for most domains, so the seed labels stay on
    staff: createStaff(ctx),
    tea: createTea(ctx),
    study: createStudy(ctx),
    poppin: createPoppin(ctx),
    crew: createCrew(ctx),
    dm: createDm(ctx),
    discover: createDiscover(ctx),
    you: createYou(ctx),
    safety: createSafety(ctx),
    hustle: createHustle(ctx),
    console: createConsole(ctx),
  };
}
