export type AppAccentThemeId =
  | 'follow-icon'
  | 'midnight'
  | 'lagoon'
  | 'aurora'
  | 'sunrise'
  | 'graphite'
  | 'ocean'

export type AppAccentTokens = {
  accent: string
  primaryBg: string
  selectedBg: string
  token: string
  tokenBg: string
}

export type AppAccentThemeSpec = {
  id: AppAccentThemeId
  nameZh: string
  nameEn: string
  swatchLight: string
  swatchDark: string
  light: AppAccentTokens | null
  dark: AppAccentTokens | null
}

export const DEFAULT_APP_ACCENT_THEME_ID: AppAccentThemeId = 'midnight'

export const APP_ACCENT_THEMES: readonly AppAccentThemeSpec[] = [
  {
    id: 'follow-icon',
    nameZh: '跟随图标',
    nameEn: 'Follow Icon',
    swatchLight: '#3B52E6',
    swatchDark: '#5B73FF',
    light: null,
    dark: null
  },
  {
    id: 'midnight',
    nameZh: '午夜靛蓝',
    nameEn: 'Midnight Indigo',
    swatchLight: '#3B52E6',
    swatchDark: '#5B73FF',
    light: {
      accent: '#3B52E6',
      primaryBg: '#3B52E6',
      selectedBg: '#1A3B52E6',
      token: '#3146CC',
      tokenBg: '#1F3B52E6'
    },
    dark: {
      accent: '#5B73FF',
      primaryBg: '#5B73FF',
      selectedBg: '#2E5B73FF',
      token: '#9AA8FF',
      tokenBg: '#335B73FF'
    }
  },
  {
    id: 'lagoon',
    nameZh: '湖光青',
    nameEn: 'Lagoon Teal',
    swatchLight: '#0E7C6B',
    swatchDark: '#28B8A4',
    light: {
      accent: '#0E7C6B',
      primaryBg: '#0E7C6B',
      selectedBg: '#1A0E7C6B',
      token: '#0B6356',
      tokenBg: '#1F0E7C6B'
    },
    dark: {
      accent: '#28B8A4',
      primaryBg: '#178F7E',
      selectedBg: '#2E28B8A4',
      token: '#6CE3D2',
      tokenBg: '#3328B8A4'
    }
  },
  {
    id: 'aurora',
    nameZh: '极光紫',
    nameEn: 'Aurora Violet',
    swatchLight: '#6D3AE6',
    swatchDark: '#9C7CFF',
    light: {
      accent: '#6D3AE6',
      primaryBg: '#6D3AE6',
      selectedBg: '#1A6D3AE6',
      token: '#5829C7',
      tokenBg: '#1F6D3AE6'
    },
    dark: {
      accent: '#9C7CFF',
      primaryBg: '#7C5CFF',
      selectedBg: '#2E9C7CFF',
      token: '#C4B2FF',
      tokenBg: '#339C7CFF'
    }
  },
  {
    id: 'sunrise',
    nameZh: '晨曦珊瑚',
    nameEn: 'Sunrise Coral',
    swatchLight: '#D93848',
    swatchDark: '#FB6F7E',
    light: {
      accent: '#D93848',
      primaryBg: '#D93848',
      selectedBg: '#1AD93848',
      token: '#B82836',
      tokenBg: '#1FD93848'
    },
    dark: {
      accent: '#FB6F7E',
      primaryBg: '#E14959',
      selectedBg: '#2EFB6F7E',
      token: '#FFA3AD',
      tokenBg: '#33FB6F7E'
    }
  },
  {
    id: 'graphite',
    nameZh: '石墨灰',
    nameEn: 'Graphite',
    swatchLight: '#3F4752',
    swatchDark: '#A0A9B5',
    light: {
      accent: '#3F4752',
      primaryBg: '#3F4752',
      selectedBg: '#1A3F4752',
      token: '#2E353E',
      tokenBg: '#1F3F4752'
    },
    dark: {
      accent: '#A0A9B5',
      primaryBg: '#525B68',
      selectedBg: '#2EA0A9B5',
      token: '#C5CDD8',
      tokenBg: '#33A0A9B5'
    }
  },
  {
    id: 'ocean',
    nameZh: '晴空蓝',
    nameEn: 'Classic Blue',
    swatchLight: '#1D63DC',
    swatchDark: '#4B8BFF',
    light: {
      accent: '#1D63DC',
      primaryBg: '#1D63DC',
      selectedBg: '#1A1D63DC',
      token: '#164FB3',
      tokenBg: '#1F1D63DC'
    },
    dark: {
      accent: '#4B8BFF',
      primaryBg: '#3276F2',
      selectedBg: '#2E4B8BFF',
      token: '#8AB4FF',
      tokenBg: '#334B8BFF'
    }
  }
]

export function normalizeAppAccentThemeId(value: unknown): AppAccentThemeId {
  if (typeof value === 'string') {
    for (let i = 0; i < APP_ACCENT_THEMES.length; i++) {
      if (APP_ACCENT_THEMES[i].id === value) {
        return APP_ACCENT_THEMES[i].id
      }
    }
  }
  return DEFAULT_APP_ACCENT_THEME_ID
}

export function accentThemeIdForAppIcon(iconId: string): AppAccentThemeId {
  if (iconId === 'lagoon') {
    return 'lagoon'
  }
  if (iconId === 'aurora') {
    return 'aurora'
  }
  if (iconId === 'sunrise') {
    return 'sunrise'
  }
  if (iconId === 'graphite') {
    return 'graphite'
  }
  return 'midnight'
}

export function findAppAccentTheme(id: AppAccentThemeId): AppAccentThemeSpec {
  for (let i = 0; i < APP_ACCENT_THEMES.length; i++) {
    if (APP_ACCENT_THEMES[i].id === id) {
      return APP_ACCENT_THEMES[i]
    }
  }
  return APP_ACCENT_THEMES[1]
}

export function resolveAppAccentTokens(
  themeId: AppAccentThemeId,
  isDark: boolean,
  activeIconId: string
): AppAccentTokens {
  const effectiveId: AppAccentThemeId =
    themeId === 'follow-icon' ? accentThemeIdForAppIcon(activeIconId) : themeId
  const spec = findAppAccentTheme(effectiveId)
  const fallback = APP_ACCENT_THEMES[1]
  if (isDark) {
    return spec.dark ?? fallback.dark!
  }
  return spec.light ?? fallback.light!
}
