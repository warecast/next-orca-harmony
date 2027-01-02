import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { CustomColors, CustomTheme, ThemeControl } from '@kit.ArkUI';
import { APP_ICON_DEFAULT_ID } from '../platform/app-icon-catalog';
import { getActiveAppIconId } from '../platform/app-icon-service';
import {
  AppAccentThemeId,
  AppAccentTokens,
  DEFAULT_APP_ACCENT_THEME_ID,
  normalizeAppAccentThemeId,
  resolveAppAccentTokens
} from './app-accent-themes';

const STORE_NAME = 'orca-harmony-settings';
const KEY_APP_ACCENT_THEME = 'app_accent_theme_v1';

class PodPilotCustomColors implements CustomColors {
  brand: ResourceColor;
  fontEmphasize: ResourceColor;
  iconEmphasize: ResourceColor;
  compBackgroundEmphasize: ResourceColor;
  compEmphasizeSecondary: ResourceColor;
  interactiveFocus: ResourceColor;
  interactiveActive: ResourceColor;

  constructor(tokens: AppAccentTokens) {
    this.brand = tokens.accent;
    this.fontEmphasize = tokens.accent;
    this.iconEmphasize = tokens.accent;
    this.compBackgroundEmphasize = tokens.primaryBg;
    this.compEmphasizeSecondary = tokens.selectedBg;
    this.interactiveFocus = tokens.accent;
    this.interactiveActive = tokens.accent;
  }
}

class PodPilotCustomTheme implements CustomTheme {
  colors: CustomColors;

  constructor(tokens: AppAccentTokens) {
    this.colors = new PodPilotCustomColors(tokens);
  }
}

@ObservedV2
export class AppAccentState {
  @Trace themeId: AppAccentThemeId = DEFAULT_APP_ACCENT_THEME_ID;
  @Trace activeIconId: string = APP_ICON_DEFAULT_ID;
  @Trace isDark: boolean = false;
  @Trace accent: string = '#2C52E8';
  @Trace accentSecondary: string = '#7846EA';
  @Trace primaryBg: string = '#2C52E8';
  @Trace gradientStart: string = '#2452F0';
  @Trace gradientEnd: string = '#7E46F0';
  @Trace glowColor: string = '#2E2C52E8';
  @Trace selectedBg: string = '#242C52E8';
  @Trace token: string = '#2342C4';
  @Trace tokenBg: string = '#202C52E8';
  @Trace pageBg: string = '#F2F5FC';
  @Trace cardBg: string = '#FFFFFF';
  @Trace panelBg: string = '#E8EEF9';
  @Trace cardBorder: string = '#140F172A';
  @Trace tabBarMaskColor: string = '#E0F2F5FC';
  @Trace tabBarScrimBg: string = '#CCFFFFFF';

  private context: common.Context | null = null;
  private initialized: boolean = false;

  init(context: common.Context, isDark: boolean): void {
    this.context = context;
    this.isDark = isDark;
    try {
      const store = preferences.getPreferencesSync(context, { name: STORE_NAME });
      const raw = store.getSync(KEY_APP_ACCENT_THEME, DEFAULT_APP_ACCENT_THEME_ID) as Object;
      this.themeId = normalizeAppAccentThemeId(raw);
    } catch {
      this.themeId = DEFAULT_APP_ACCENT_THEME_ID;
    }
    this.initialized = true;
    this.recompute();
    void getActiveAppIconId().then((id: string) => {
      if (id && id !== this.activeIconId) {
        this.activeIconId = id;
        if (this.themeId === 'follow-icon') {
          this.recompute();
        }
      }
    }).catch(() => {});
  }

  setThemeId(themeId: AppAccentThemeId, context?: common.Context): void {
    const normalized = normalizeAppAccentThemeId(themeId);
    if (context) {
      this.context = context;
    }
    this.themeId = normalized;
    this.recompute();
    this.persist();
  }

  setDarkMode(isDark: boolean): void {
    if (this.isDark === isDark && this.initialized) {
      return;
    }
    this.isDark = isDark;
    this.recompute();
  }

  onAppIconChanged(iconId: string): void {
    if (!iconId) {
      return;
    }
    this.activeIconId = iconId;
    if (this.themeId === 'follow-icon') {
      this.recompute();
    }
  }

  applySystemTheme(): void {
    const tokens = resolveAppAccentTokens(this.themeId, this.isDark, this.activeIconId);
    try {
      ThemeControl.setDefaultTheme(new PodPilotCustomTheme(tokens));
    } catch {
      // Ignore if ThemeControl is unavailable before loadContent or outside UI runtime
    }
  }

  private recompute(): void {
    const tokens = resolveAppAccentTokens(this.themeId, this.isDark, this.activeIconId);
    this.accent = tokens.accent;
    this.accentSecondary = tokens.accentSecondary;
    this.primaryBg = tokens.primaryBg;
    this.gradientStart = tokens.gradientStart;
    this.gradientEnd = tokens.gradientEnd;
    this.glowColor = tokens.glowColor;
    this.selectedBg = tokens.selectedBg;
    this.token = tokens.token;
    this.tokenBg = tokens.tokenBg;
    this.pageBg = tokens.pageBg;
    this.cardBg = tokens.cardBg;
    this.panelBg = tokens.panelBg;
    this.cardBorder = tokens.cardBorder;
    this.tabBarMaskColor = tokens.tabBarMaskColor;
    this.tabBarScrimBg = tokens.tabBarScrimBg;
    this.applySystemTheme();
  }

  private persist(): void {
    if (!this.context) {
      return;
    }
    try {
      const store = preferences.getPreferencesSync(this.context, { name: STORE_NAME });
      store.putSync(KEY_APP_ACCENT_THEME, this.themeId);
      store.flush().catch(() => {});
    } catch {
      // Best-effort persistence for accent theme preference
    }
  }
}

export const appAccent: AppAccentState = new AppAccentState();
