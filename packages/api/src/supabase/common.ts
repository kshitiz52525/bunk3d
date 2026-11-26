import type { SupabaseClient } from '@supabase/supabase-js';

/** What every domain adapter receives. */
export type AdapterDeps = { client: SupabaseClient };

export function fail(what: string, e: { message?: string } | null | undefined): never {
  throw new Error(e?.message ?? `${what} failed`);
}

/**
 * Call a database function. Database functions raise short codes ('verify_required', 'restricted', ...);
 * the thrown Error's message is that code, so screens and tests can match on it exactly like with the mock.
 */
export async function rpc<T>(client: SupabaseClient, fn: string, args?: Record<string, unknown>): Promise<T> {
  const { data, error } = await client.rpc(fn, args);
  if (error) fail(fn, error);
  return data as T;
}

/** The signed-in user's id, from the stored session (no network round trip). */
export async function currentUserId(client: SupabaseClient): Promise<string> {
  const { data } = await client.auth.getSession();
  const id = data.session?.user.id;
  if (!id) throw new Error('not_authenticated');
  return id;
}

export const ms = (iso: string | null | undefined): number => (iso ? Date.parse(iso) : 0);
