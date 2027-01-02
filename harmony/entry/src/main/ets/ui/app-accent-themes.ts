export type AppAccentThemeId =
  | 'follow-icon'
  | 'midnight'
  | 'daylight'
  | 'lagoon'
  | 'aurora'
  | 'sunrise'
  | 'graphite'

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
  tabBarMaskColor: string
  tabBarScrimBg: string
}

export type AppAccentThemeSpec = {
  id: AppAccentThemeId
  iconId: string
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

function withAlphaHex(rgbHex: string, alphaHex: string): string {
  const clean = rgbHex.startsWith('#') ? rgbHex.slice(1) : rgbHex
  const rgb = clean.length === 8 ? clean.slice(2) : clean
  return `#${alphaHex}${rgb}`
}

function parseTokens(spec: string, isDark: boolean): AppAccentTokens {
  const c = spec.split(' ')
  const pageBg = c[8]
  const cardBg = c[9]
  const panelBg = c[10]
  return {
    accent: c[0],
    accentSecondary: c[1],
    primaryBg: c[12] ?? c[0],
    gradientStart: c[2],
    gradientEnd: c[3],
    glowColor: c[4],
    selectedBg: c[5],
    token: c[6],
    tokenBg: c[7],
    pageBg,
    cardBg,
    panelBg,
    cardBorder: c[11],
    tabBarMaskColor: withAlphaHex(pageBg, isDark ? 'D9' : 'E0'),
    tabBarScrimBg: withAlphaHex(isDark ? panelBg : cardBg, isDark ? 'BD' : 'CC')
  }
}

export const APP_ACCENT_THEMES: readonly AppAccentThemeSpec[] = [
  {
    id: 'follow-icon',
    iconId: 'midnight',
    nameZh: '跟随图标',
    nameEn: 'Follow Icon',
    swatchLight: '#2C52E8',
    swatchDark: '#6E8BFF',
    swatchStart: '#2452F0',
    swatchEnd: '#7E46F0',
    swatchBgLight: '#F2F5FC',
    swatchBgDark: '#050816',
    light: null,
    dark: null
  },
  {
    id: 'midnight',
    iconId: 'midnight',
    nameZh: '午夜蓝',
    nameEn: 'Midnight',
    swatchLight: '#2C52E8',
    swatchDark: '#6E8BFF',
    swatchStart: '#2D5EF8',
    swatchEnd: '#8B4CF7',
    swatchBgLight: '#F2F5FC',
    swatchBgDark: '#050816',
    light: parseTokens(
      '#2C52E8 #7846EA #2452F0 #7E46F0 #2E2C52E8 #242C52E8 #2342C4 #202C52E8 #F2F5FC #FFFFFF #E8EEF9 #140F172A #2C52E8',
      false
    ),
    dark: parseTokens(
      '#6E8BFF #A87BFF #2D5EF8 #7E46F0 #383B6CFF #326E8BFF #AEC0FF #266E8BFF #050816 #0E142A #0A0F21 #1EFFFFFF #2D5EF8',
      true
    )
  },
  {
    id: 'daylight',
    iconId: 'daylight',
    nameZh: '日光白',
    nameEn: 'Daylight',
    swatchLight: '#1261E8',
    swatchDark: '#5CA4FF',
    swatchStart: '#0E6CF5',
    swatchEnd: '#8E44F2',
    swatchBgLight: '#F6F9FF',
    swatchBgDark: '#070E1C',
    light: parseTokens(
      '#1261E8 #8442EE #0D5EE0 #7C3AED #2B1261E8 #221261E8 #0D4EC2 #1E1261E8 #F6F9FF #FFFFFF #ECF2FE #140F172A #1261E8',
      false
    ),
    dark: parseTokens(
      '#5CA4FF #B07CFF #1D68E8 #8344EB #362278FA #305CA4FF #A2CCFF #245CA4FF #070E1C #101A30 #0C1426 #1EFFFFFF #1D68E8',
      true
    )
  },
  {
    id: 'lagoon',
    iconId: 'lagoon',
    nameZh: '湖光青',
    nameEn: 'Lagoon',
    swatchLight: '#08857D',
    swatchDark: '#32DFBE',
    swatchStart: '#00B8D4',
    swatchEnd: '#32DE9B',
    swatchBgLight: '#F1FAF8',
    swatchBgDark: '#03131B',
    light: parseTokens(
      '#067A73 #0D7F62 #04768A #0D7F62 #2B08857D #2408857D #05615B #2008857D #F1FAF8 #FFFFFF #E4F4F1 #140F172A #067A73',
      false
    ),
    dark: parseTokens(
      '#32DFBE #4BE8A6 #04768A #0D7F62 #3800B8D4 #3232DFBE #88F0DC #2432DFBE #03131B #0A202B #071923 #1EFFFFFF #067A73',
      true
    )
  },
  {
    id: 'aurora',
    iconId: 'aurora',
    nameZh: '极光紫',
    nameEn: 'Aurora',
    swatchLight: '#683CE8',
    swatchDark: '#AF85FF',
    swatchStart: '#4C58F8',
    swatchEnd: '#B562FF',
    swatchBgLight: '#F6F2FC',
    swatchBgDark: '#110421',
    light: parseTokens(
      '#683CE8 #A644EA #3F4CF0 #9333EA #2E683CE8 #24683CE8 #532CC4 #20683CE8 #F6F2FC #FFFFFF #ECE6F8 #140F172A #683CE8',
      false
    ),
    dark: parseTokens(
      '#AF85FF #D48BFF #4450EE #9333EA #3A8C55FF #32AF85FF #D8C2FF #26AF85FF #110421 #1C0D33 #160929 #1EFFFFFF #683CE8',
      true
    )
  },
  {
    id: 'sunrise',
    iconId: 'sunrise',
    nameZh: '晨曦橙',
    nameEn: 'Sunrise',
    swatchLight: '#DC4558',
    swatchDark: '#FF8272',
    swatchStart: '#F57A22',
    swatchEnd: '#E63E76',
    swatchBgLight: '#FDF7F2',
    swatchBgDark: '#170A0D',
    light: parseTokens(
      '#DC4558 #F06E22 #C84B09 #D1255C #2EDC4558 #24DC4558 #B63245 #20DC4558 #FDF7F2 #FFFFFF #F6EBE2 #141C1410 #C93349',
      false
    ),
    dark: parseTokens(
      '#FF8272 #FF9A4C #C84B09 #D1255C #38E63E76 #34FF8272 #FFBCB3 #28FF8272 #170A0D #251318 #1E0E13 #1EFFFFFF #C93349',
      true
    )
  },
  {
    id: 'graphite',
    iconId: 'graphite',
    nameZh: '石墨黑',
    nameEn: 'Graphite',
    swatchLight: '#2E343F',
    swatchDark: '#D2D9E3',
    swatchStart: '#565F6D',
    swatchEnd: '#818B9A',
    swatchBgLight: '#F4F5F7',
    swatchBgDark: '#040507',
    light: parseTokens(
      '#2E343F #626B7A #3A414E #525B69 #242E343F #222E343F #242933 #1E2E343F #F4F5F7 #FFFFFF #E9ECEF #140F172A #2E343F',
      false
    ),
    dark: parseTokens(
      '#D2D9E3 #939DAC #48515E #565F6D #306E7887 #30D2D9E3 #E6EBF2 #24D2D9E3 #040507 #121419 #0C0E12 #22FFFFFF #48515E',
      true
    )
  }
]

export function normalizeAppAccentThemeId(value: unknown): AppAccentThemeId {
  if (value === 'ocean') {
    return 'daylight'
  }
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
  if (iconId === 'daylight') {
    return 'daylight'
  }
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
