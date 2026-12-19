import { writable } from 'svelte/store';

export type ThemeMode = 'dark' | 'light';

const STORAGE_KEY = 'imw_theme';

function loadInitialTheme(): ThemeMode {
  if (typeof window === 'undefined') return 'dark';
  try {
    const saved = window.localStorage.getItem(STORAGE_KEY);
    return saved === 'light' ? 'light' : 'dark';
  } catch {
    return 'dark';
  }
}

function applyTheme(mode: ThemeMode) {
  if (typeof document !== 'undefined') {
    document.documentElement.setAttribute('data-theme', mode);
  }
  if (typeof window !== 'undefined') {
    try {
      window.localStorage.setItem(STORAGE_KEY, mode);
    } catch {
      // ignore storage quota / private mode errors
    }
  }
}

const initial: ThemeMode = loadInitialTheme();
applyTheme(initial);

export const theme = writable<ThemeMode>(initial);

export function setTheme(mode: ThemeMode) {
  applyTheme(mode);
  theme.set(mode);
}

export function toggleTheme() {
  theme.update((current) => {
    const next: ThemeMode = current === 'dark' ? 'light' : 'dark';
    applyTheme(next);
    return next;
  });
}
