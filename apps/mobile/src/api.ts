import 'react-native-url-polyfill/auto';
import AsyncStorage from '@react-native-async-storage/async-storage';
import { createClient } from '@supabase/supabase-js';
import * as WebBrowser from 'expo-web-browser';
import { AppState, Platform } from 'react-native';
import { createHybridApi, createMockApi, type BunkApi } from '@bunk3d/api';

WebBrowser.maybeCompleteAuthSession();

const url = process.env.EXPO_PUBLIC_SUPABASE_URL;
const anonKey = process.env.EXPO_PUBLIC_SUPABASE_ANON_KEY;

/**
 * Real backend when EXPO_PUBLIC_SUPABASE_URL and EXPO_PUBLIC_SUPABASE_ANON_KEY are set (see .env.example),
 * otherwise the mock with seed data. Domains still on seed data are listed in packages/api/src/supabase/hybrid.ts.
 */
function create(): BunkApi {
  if (!url || !anonKey) return createMockApi();
  const client = createClient(url, anonKey, {
    auth: { storage: AsyncStorage, autoRefreshToken: true, persistSession: true, detectSessionInUrl: Platform.OS === 'web' },
  });
  if (Platform.OS !== 'web') {
    // Native: only refresh tokens while the app is in the foreground.
    AppState.addEventListener('change', (s) => { if (s === 'active') client.auth.startAutoRefresh(); else client.auth.stopAutoRefresh(); });
  }
  const web = Platform.OS === 'web';
  return createHybridApi({
    client,
    demoOtp: process.env.EXPO_PUBLIC_DEMO_OTP === 'true',
    oauthRedirectTo: web ? window.location.origin : 'bunk3d://auth',
    openOAuth: web ? undefined : async (authUrl, redirectTo) => {
      const r = await WebBrowser.openAuthSessionAsync(authUrl, redirectTo);
      return r.type === 'success' ? r.url : null;
    },
  });
}

export const api = create();
/** True while screens run on the real backend for the migrated domains. */
export const usingSupabase = Boolean(url && anonKey);
