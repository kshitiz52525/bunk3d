import { DarkTheme, ThemeProvider, Stack } from 'expo-router';
import * as SplashScreen from 'expo-splash-screen';
import { StatusBar } from 'expo-status-bar';
import { useEffect, useState } from 'react';
import { Inter_500Medium, Inter_600SemiBold, Inter_800ExtraBold, useFonts } from '@expo-google-fonts/inter';
import { Unbounded_800ExtraBold } from '@expo-google-fonts/unbounded';
import { color } from '@bunk3d/ui';
import { ApiProvider } from '@bunk3d/api';
import { api } from '@/api';

SplashScreen.preventAutoHideAsync();

// The app is dark only. There is no light theme.
const theme = {
  ...DarkTheme,
  colors: { ...DarkTheme.colors, background: color.bg, card: color.bg, text: color.ink, border: color.line, primary: color.lime },
};

export default function RootLayout() {
  const [loaded, error] = useFonts({ Inter_500Medium, Inter_600SemiBold, Inter_800ExtraBold, Unbounded_800ExtraBold });
  // Wait for any saved sign-in to be restored, so the first screen is the right one. A failed restore must not block the app.
  const [restored, setRestored] = useState(false);
  useEffect(() => { api.auth.ready().catch(() => {}).finally(() => setRestored(true)); }, []);
  // A failed font download must not prevent the app from opening.
  const ready = (loaded || !!error) && restored;
  useEffect(() => {
    if (ready) SplashScreen.hideAsync();
  }, [ready]);
  if (!ready) return null;
  return (
    <ApiProvider api={api}>
      <ThemeProvider value={theme}>
        <StatusBar style="light" />
        {/* Real stack navigation: Back always returns to the previous screen. */}
        <Stack screenOptions={{ headerShown: false, contentStyle: { backgroundColor: color.bg } }} />
      </ThemeProvider>
    </ApiProvider>
  );
}
