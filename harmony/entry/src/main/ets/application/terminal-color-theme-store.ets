import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import {
  DEFAULT_TERMINAL_COLOR_THEME_ID,
  normalizeTerminalColorThemeId,
  resolveTerminalColorPalette,
  TerminalColorThemeId
} from '../features/terminal/terminal-color-themes';

export function buildPresetThemeRecord(
  id: TerminalColorThemeId,
  isDark: boolean,
  hostCustomTheme?: Record<string, Object>
): Record<string, Object> {
  if (id === 'auto' && hostCustomTheme) {
    return hostCustomTheme;
  }
  const resolved = resolveTerminalColorPalette(id, isDark);
  const p = resolved.palette;
  const themeMap: Record<string, Object> = {
    'background': p.background,
    'foreground': p.foreground,
    'cursor': p.cursor,
    'cursorAccent': p.cursorAccent,
    'selectionBackground': p.selectionBackground,
    'selectionForeground': p.selectionForeground,
    'black': p.black,
    'red': p.red,
    'green': p.green,
    'yellow': p.yellow,
    'blue': p.blue,
    'magenta': p.magenta,
    'cyan': p.cyan,
    'white': p.white,
    'brightBlack': p.brightBlack,
    'brightRed': p.brightRed,
    'brightGreen': p.brightGreen,
    'brightYellow': p.brightYellow,
    'brightBlue': p.brightBlue,
    'brightMagenta': p.brightMagenta,
    'brightCyan': p.brightCyan,
    'brightWhite': p.brightWhite
  };
  return { 'mode': resolved.mode, 'theme': themeMap };
}

export type TerminalColorThemeListener = (themeId: TerminalColorThemeId) => void;

const TERMINAL_PREFS_STORE_NAME = 'orca-harmony-terminal-prefs';
const KEY_COLOR_THEME_ID = 'terminal_color_theme_v1';

class TerminalColorThemeStore {
  private prefs: preferences.Preferences | null = null;
  private loaded: boolean = false;
  private themeId: TerminalColorThemeId = DEFAULT_TERMINAL_COLOR_THEME_ID;
  private readonly listeners: Set<TerminalColorThemeListener> = new Set();

  ensureLoaded(context: common.Context | undefined): TerminalColorThemeId {
    if (!this.loaded && context) {
      try {
        this.prefs = preferences.getPreferencesSync(context, { name: TERMINAL_PREFS_STORE_NAME });
        const raw = this.prefs.getSync(KEY_COLOR_THEME_ID, DEFAULT_TERMINAL_COLOR_THEME_ID);
        this.themeId = normalizeTerminalColorThemeId(raw as Object);
        this.loaded = true;
      } catch {
        this.loaded = true;
      }
    }
    return this.themeId;
  }

  getThemeId(): TerminalColorThemeId {
    return this.themeId;
  }

  setThemeId(themeId: TerminalColorThemeId, context?: common.Context): void {
    const normalized = normalizeTerminalColorThemeId(themeId);
    if (this.themeId === normalized && this.loaded) {
      return;
    }
    this.themeId = normalized;
    this.persist(context);
    this.emit();
  }

  subscribe(listener: TerminalColorThemeListener): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  private persist(context?: common.Context): void {
    try {
      if (!this.prefs && context) {
        this.prefs = preferences.getPreferencesSync(context, { name: TERMINAL_PREFS_STORE_NAME });
      }
      if (this.prefs) {
        this.prefs.putSync(KEY_COLOR_THEME_ID, this.themeId);
        this.prefs.flush().catch(() => {});
      }
      this.loaded = true;
    } catch {
      // Keep in-memory setting even if Preferences flush fails.
    }
  }

  private emit(): void {
    const snapshot = this.themeId;
    this.listeners.forEach((listener: TerminalColorThemeListener) => {
      try {
        listener(snapshot);
      } catch {
        // Isolate listener failures.
      }
    });
  }
}

export const terminalColorThemeStore: TerminalColorThemeStore = new TerminalColorThemeStore();
