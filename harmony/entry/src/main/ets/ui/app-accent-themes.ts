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
  accentSecondary: string
  primaryBg: string
  gradientStart: string
  gradientEnd: string
  glowColor: string
  selectedBg: string
  token: string
  tokenBg: string
  pageBg: string
  cardBg: string
  panelBg: string
  cardBorder: string
}

export type AppAccentThemeSpec = {
  id: AppAccentThemeId
  nameZh: string
  nameEn: string
  swatchLight: string
  swatchDark: string
  swatchStart: string
  swatchEnd: string
  swatchBgLight: string
  swatchBgDark: string
  light: AppAccentTokens | null
  dark: AppAccentTokens | null
}

export const DEFAULT_APP_ACCENT_THEME_ID: AppAccentThemeId = 'midnight'

function parseTokens(spec: string): AppAccentTokens {
  const c = spec.split(' ')
  return {
    accent: c[0],
    accentSecondary: c[1],
    primaryBg: c[0],
    gradientStart: c[2],
    gradientEnd: c[3],
    glowColor: c[4],
    selectedBg: c[5],
    token: c[6],
    tokenBg: c[7],
    pageBg: c[8],
    cardBg: c[9],
    panelBg: c[10],
    cardBorder: c[11]
  }
}

export const APP_ACCENT_THEMES: readonly AppAccentThemeSpec[] = [
  {
    id: 'follow-icon',
    nameZh: '跟随图标',
    nameEn: 'Follow Icon',
    swatchLight: '#3452E6',
    swatchDark: '#6E85FF',
    swatchStart: '#3B6CFF',
    swatchEnd: '#A855F7',
    swatchBgLight: '#F1F4FF',
    swatchBgDark: '#05091A',
    light: null,
    dark: null
  },
  {
    id: 'midnight',
    nameZh: '午夜蓝',
    nameEn: 'Midnight',
    swatchLight: '#3452E6',
    swatchDark: '#6E85FF',
    swatchStart: '#3B6CFF',
    swatchEnd: '#A855F7',
    swatchBgLight: '#F1F4FF',
    swatchBgDark: '#05091A',
    light: parseTokens(
      '#3452E6 #8B3DFF #2E5BFF #8B3DFF #403452E6 #1F3452E6 #2B45CC #243452E6 #F1F4FF #FFFFFF #E9EEFF #243452E6'
    ),
    dark: parseTokens(
      '#6E85FF #B87DFF #3B6CFF #A855F7 #525B73FF #336E85FF #A8B8FF #336E85FF #05091A #101733 #0B1126 #336E85FF'
    )
  },
  {
    id: 'lagoon',
    nameZh: '湖光青',
    nameEn: 'Lagoon',
    swatchLight: '#0B8579',
    swatchDark: '#28E0B9',
    swatchStart: '#00C6E0',
    swatchEnd: '#2EE89E',
    swatchBgLight: '#EDFBF8',
    swatchBgDark: '#02141E',
    light: parseTokens(
      '#0B8579 #00A8C6 #009BB8 #10B981 #3D0B8579 #1F0B8579 #08695F #240B8579 #EDFBF8 #FFFFFF #E0F6F1 #260B8579'
    ),
    dark: parseTokens(
      '#28E0B9 #38D9F5 #00C6E0 #2EE89E #5200C6E0 #3328E0B9 #7AF0D8 #3328E0B9 #02141E #0A222E #061A24 #3328E0B9'
    )
  },
  {
    id: 'aurora',
    nameZh: '极光紫',
    nameEn: 'Aurora',
    swatchLight: '#7636E8',
    swatchDark: '#B585FF',
    swatchStart: '#5B6BFF',
    swatchEnd: '#D95BFF',
    swatchBgLight: '#F7F1FF',
    swatchBgDark: '#130422',
    light: parseTokens(
      '#7636E8 #C026D3 #5B3DF5 #C026D3 #407636E8 #1F7636E8 #5F24C7 #247636E8 #F7F1FF #FFFFFF #EFE5FF #267636E8'
    ),
    dark: parseTokens(
      '#B585FF #E47BFF #5B6BFF #D95BFF #52A855F7 #38B585FF #D4B8FF #38B585FF #130422 #220E38 #1A0A2B #38B585FF'
    )
  },
  {
    id: 'sunrise',
    nameZh: '晨曦橙',
    nameEn: 'Sunrise',
    swatchLight: '#DF3D52',
    swatchDark: '#FF7D70',
    swatchStart: '#FF8524',
    swatchEnd: '#F43F7A',
    swatchBgLight: '#FFF5EE',
    swatchBgDark: '#1A090D',
    light: parseTokens(
      '#DF3D52 #FF7018 #FF7018 #E12D6A #40EC3B7A #1FDF3D52 #B82B3E #24DF3D52 #FFF5EE #FFFFFF #FFEAE0 #26DF3D52'
    ),
    dark: parseTokens(
      '#FF7D70 #FF9E44 #FF8524 #F43F7A #52F43F7A #38FF7D70 #FFB3A8 #38FF7D70 #1A090D #2C1219 #220D13 #38FF7D70'
    )
  },
  {
    id: 'graphite',
    nameZh: '石墨黑',
    nameEn: 'Graphite',
    swatchLight: '#343B46',
    swatchDark: '#C2CBD6',
    swatchStart: '#4E5663',
    swatchEnd: '#86909E',
    swatchBgLight: '#F2F3F6',
    swatchBgDark: '#030406',
    light: parseTokens(
      '#343B46 #646E7D #2C323B #5B6470 #33343B46 #1A343B46 #282E38 #1F343B46 #F2F3F6 #FFFFFF #E7E9EE #24343B46'
    ),
    dark: parseTokens(
      '#C2CBD6 #8B95A3 #4E5663 #86909E #47687382 #2EC2CBD6 #DCE3EC #2EC2CBD6 #030406 #14171D #0D0F14 #2EFFFFFF'
    )
  },
  {
    id: 'ocean',
    nameZh: '晴空蓝',
    nameEn: 'Ocean',
    swatchLight: '#156CE0',
    swatchDark: '#4FB8FF',
    swatchStart: '#22B8FF',
    swatchEnd: '#4B7BFF',
    swatchBgLight: '#EEF6FF',
    swatchBgDark: '#051221',
    light: parseTokens(
      '#156CE0 #0284C7 #0284C7 #2563EB #3D156CE0 #1F156CE0 #0F54B5 #24156CE0 #EEF6FF #FFFFFF #E2F0FF #24156CE0'
    ),
    dark: parseTokens(
      '#4FB8FF #7098FF #22B8FF #4B7BFF #5222B8FF #334FB8FF #99D6FF #334FB8FF #051221 #0E2138 #09182B #334FB8FF'
    )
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
