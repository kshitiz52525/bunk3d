import type { SupabaseClient } from '@supabase/supabase-js';
import type { BunkApi } from '../contract';
import { createCtx } from '../mock/ctx';
import { createStaff } from '../mock/staff';
import { createYou } from '../mock/you';
import { createConsole } from '../mock/console';
import { createSupabaseIdentity, type SupabaseIdentityOptions } from './identity';
import { createSupabaseTea } from './tea';
import { createSupabaseSafety } from './safety';
import { createSupabaseStudy } from './study';
import { createSupabasePoppin } from './poppin';
import { createSupabaseCrew } from './crew';
import { createSupabaseDm } from './dm';
import { createSupabaseDiscover } from './discover';
import { createSupabaseHustle } from './hustle';
import { createRealYou } from './you-real';

export type HybridOptions = Omit<SupabaseIdentityOptions, 'onSession'> & { client: SupabaseClient };

/**
 * The real backend for every student-app domain. Still on seed data: `you` (own profile page, notices, search,
 * settings), console staff sign-in and the web consoles. The mock slices read the signed-in user from a shared
 * context, so the real session is mirrored into it. Remove those lines as they get Supabase adapters.
 */
export function createHybridApi(o: HybridOptions): BunkApi {
  const ctx = createCtx({ persist: false });
  const identity = createSupabaseIdentity({
    ...o,
    onSession: (s, profile) => {
      ctx.profile = profile ? { ...profile } : null;
      ctx.setSession(s);
    },
  });
  const deps = { client: o.client };
  return {
    ...identity,
    mode: 'mock', // some screens still show seed data, so the seed labels stay on
    staff: createStaff(ctx),
    you: createRealYou(createYou(ctx), o.client),
    console: createConsole(ctx),
    tea: createSupabaseTea(deps),
    safety: createSupabaseSafety(deps),
    study: createSupabaseStudy(deps),
    poppin: createSupabasePoppin(deps),
    crew: createSupabaseCrew(deps),
    dm: createSupabaseDm(deps),
    discover: createSupabaseDiscover(deps),
    hustle: createSupabaseHustle(deps),
  };
}
