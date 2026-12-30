export type TerminalColorThemeId =
  | 'auto'
  | 'podpilot-midnight'
  | 'podpilot-daylight'
  | 'tokyo-night'
  | 'catppuccin-mocha'
  | 'catppuccin-latte'
  | 'dracula'
  | 'nord'
  | 'gruvbox-dark'
  | 'solarized-light'

export type TerminalColorPalette = {
  background: string
  foreground: string
  cursor: string
  cursorAccent: string
  selectionBackground: string
  selectionForeground: string
  black: string
  red: string
  green: string
  yellow: string
  blue: string
  magenta: string
  cyan: string
  white: string
  brightBlack: string
  brightRed: string
  brightGreen: string
  brightYellow: string
  brightBlue: string
  brightMagenta: string
  brightCyan: string
  brightWhite: string
}

export type TerminalColorThemeSpec = {
  id: TerminalColorThemeId
  nameEn: string
  nameZh: string
  mode: 'auto' | 'dark' | 'light'
  swatchBg: string
  swatchFg: string
  swatchAccents: readonly [string, string, string]
  palette: TerminalColorPalette | null
}

export type ResolvedTerminalColorTheme = {
  mode: 'dark' | 'light'
  palette: TerminalColorPalette
}

export const DEFAULT_TERMINAL_COLOR_THEME_ID: TerminalColorThemeId = 'auto'

function parsePalette(spec: string): TerminalColorPalette {
  const c = spec.split(' ')
  return {
    background: c[0],
    foreground: c[1],
    cursor: c[2],
    cursorAccent: c[0],
    selectionBackground: c[3],
    selectionForeground: c[4],
    black: c[5],
    red: c[6],
    green: c[7],
    yellow: c[8],
    blue: c[9],
    magenta: c[10],
    cyan: c[11],
    white: c[12],
    brightBlack: c[13],
    brightRed: c[14],
    brightGreen: c[15],
    brightYellow: c[16],
    brightBlue: c[17],
    brightMagenta: c[18],
    brightCyan: c[19],
    brightWhite: c[20]
  }
}

const PODPILOT_MIDNIGHT = parsePalette(
  '#0d1120 #e6ecff #8ea0ff #2a386b #f5f7ff #141a2e #ff6b8a #5ad69d #f4c56a #5b73ff #b594ff #62d4ff #c4cce3 #566287 #ff87a1 #7be3b3 #fad488 #8396ff #ccb2ff #8be0ff #f5f7ff'
)
const PODPILOT_DAYLIGHT = parsePalette(
  '#f7f9fe #0b0f1e #3b52e6 #d6dffb #0b0f1e #1e2438 #cf2249 #127a4d #9a6400 #3b52e6 #7c3aed #0b7ea8 #525b75 #6b748f #e03e61 #1a9660 #b57700 #4f65f0 #9055f5 #1596c4 #0b0f1e'
)
const TOKYO_NIGHT = parsePalette(
  '#1a1b26 #c0caf5 #c0caf5 #33467c #c0caf5 #15161e #f7768e #9ece6a #e0af68 #7aa2f7 #bb9af7 #7dcfff #a9b1d6 #414868 #f7768e #9ece6a #e0af68 #7aa2f7 #bb9af7 #7dcfff #c0caf5'
)
const CATPPUCCIN_MOCHA = parsePalette(
  '#1e1e2e #cdd6f4 #f5e0dc #45475a #cdd6f4 #45475a #f38ba8 #a6e3a1 #f9e2af #89b4fa #cba6f7 #94e2d5 #bac2de #585b70 #f38ba8 #a6e3a1 #f9e2af #89b4fa #cba6f7 #94e2d5 #a6adc8'
)
const CATPPUCCIN_LATTE = parsePalette(
  '#eff1f5 #4c4f69 #dc8a78 #ccd0da #4c4f69 #5c5f77 #d20f39 #40a02b #df8e1d #1e66f5 #8839ef #179299 #acb0be #6c6f85 #d20f39 #40a02b #df8e1d #1e66f5 #8839ef #179299 #bcc0cc'
)
const DRACULA = parsePalette(
  '#282a36 #f8f8f2 #f8f8f2 #44475a #f8f8f2 #21222c #ff5555 #50fa7b #f1fa8c #bd93f9 #ff79c6 #8be9fd #f8f8f2 #6272a4 #ff6e6e #69ff94 #ffffa5 #d6acff #ff92df #a4ffff #ffffff'
)
const NORD = parsePalette(
  '#2e3440 #d8dee9 #d8dee9 #4c566a #eceff4 #3b4252 #bf616a #a3be8c #ebcb8b #81a1c1 #b48ead #88c0d0 #e5e9f0 #4c566a #bf616a #a3be8c #ebcb8b #81a1c1 #b48ead #8fbcbb #eceff4'
)
const GRUVBOX_DARK = parsePalette(
  '#282828 #ebdbb2 #ebdbb2 #504945 #fbf1c7 #282828 #cc241d #98971a #d79921 #458588 #b16286 #689d6a #a89984 #928374 #fb4934 #b8bb26 #fabd2f #83a598 #d3869b #8ec07c #ebdbb2'
)
const SOLARIZED_LIGHT = parsePalette(
  '#fdf6e3 #657b83 #657b83 #eee8d5 #073642 #073642 #dc322f #859900 #b58900 #268bd2 #d33682 #2aa198 #eee8d5 #002b36 #cb4b16 #586e75 #657b83 #839496 #6c71c4 #93a1a1 #fdf6e3'
)

export const TERMINAL_COLOR_THEMES: readonly TerminalColorThemeSpec[] = [
  {
    id: 'auto',
    nameEn: 'Auto',
    nameZh: '跟随应用',
    mode: 'auto',
    swatchBg: '#0d1120',
    swatchFg: '#f7f9fe',
    swatchAccents: ['#5b73ff', '#b594ff', '#3b52e6'],
    palette: null
  },
  {
    id: 'podpilot-midnight',
    nameEn: 'PodPilot Midnight',
    nameZh: '午夜靛蓝',
    mode: 'dark',
    swatchBg: '#0d1120',
    swatchFg: '#e6ecff',
    swatchAccents: ['#5b73ff', '#b594ff', '#5ad69d'],
    palette: PODPILOT_MIDNIGHT
  },
  {
    id: 'podpilot-daylight',
    nameEn: 'PodPilot Daylight',
    nameZh: '日光蔚蓝',
    mode: 'light',
    swatchBg: '#f7f9fe',
    swatchFg: '#0b0f1e',
    swatchAccents: ['#3b52e6', '#7c3aed', '#127a4d'],
    palette: PODPILOT_DAYLIGHT
  },
  {
    id: 'tokyo-night',
    nameEn: 'Tokyo Night',
    nameZh: 'Tokyo Night',
    mode: 'dark',
    swatchBg: '#1a1b26',
    swatchFg: '#c0caf5',
    swatchAccents: ['#7aa2f7', '#bb9af7', '#9ece6a'],
    palette: TOKYO_NIGHT
  },
  {
    id: 'catppuccin-mocha',
    nameEn: 'Catppuccin Mocha',
    nameZh: 'Catppuccin Mocha',
    mode: 'dark',
    swatchBg: '#1e1e2e',
    swatchFg: '#cdd6f4',
    swatchAccents: ['#cba6f7', '#89b4fa', '#a6e3a1'],
    palette: CATPPUCCIN_MOCHA
  },
  {
    id: 'catppuccin-latte',
    nameEn: 'Catppuccin Latte',
    nameZh: 'Catppuccin Latte',
    mode: 'light',
    swatchBg: '#eff1f5',
    swatchFg: '#4c4f69',
    swatchAccents: ['#8839ef', '#1e66f5', '#40a02b'],
    palette: CATPPUCCIN_LATTE
  },
  {
    id: 'dracula',
    nameEn: 'Dracula',
    nameZh: 'Dracula',
    mode: 'dark',
    swatchBg: '#282a36',
    swatchFg: '#f8f8f2',
    swatchAccents: ['#ff79c6', '#bd93f9', '#50fa7b'],
    palette: DRACULA
  },
  {
    id: 'nord',
    nameEn: 'Nord',
    nameZh: 'Nord',
    mode: 'dark',
    swatchBg: '#2e3440',
    swatchFg: '#d8dee9',
    swatchAccents: ['#88c0d0', '#81a1c1', '#a3be8c'],
    palette: NORD
  },
  {
    id: 'gruvbox-dark',
    nameEn: 'Gruvbox Dark',
    nameZh: 'Gruvbox Dark',
    mode: 'dark',
    swatchBg: '#282828',
    swatchFg: '#ebdbb2',
    swatchAccents: ['#fabd2f', '#fb4934', '#b8bb26'],
    palette: GRUVBOX_DARK
  },
  {
    id: 'solarized-light',
    nameEn: 'Solarized Light',
    nameZh: 'Solarized Light',
    mode: 'light',
    swatchBg: '#fdf6e3',
    swatchFg: '#657b83',
    swatchAccents: ['#268bd2', '#2aa198', '#859900'],
    palette: SOLARIZED_LIGHT
  }
]

export function normalizeTerminalColorThemeId(value: unknown): TerminalColorThemeId {
  if (typeof value === 'string') {
    for (let i = 0; i < TERMINAL_COLOR_THEMES.length; i++) {
      if (TERMINAL_COLOR_THEMES[i].id === value) {
        return TERMINAL_COLOR_THEMES[i].id
      }
    }
  }
  return DEFAULT_TERMINAL_COLOR_THEME_ID
}

export function findTerminalColorTheme(id: TerminalColorThemeId): TerminalColorThemeSpec {
  for (let i = 0; i < TERMINAL_COLOR_THEMES.length; i++) {
    if (TERMINAL_COLOR_THEMES[i].id === id) {
      return TERMINAL_COLOR_THEMES[i]
    }
  }
  return TERMINAL_COLOR_THEMES[0]
}

export function resolveTerminalColorPalette(
  id: TerminalColorThemeId,
  isDark: boolean
): ResolvedTerminalColorTheme {
  const spec = findTerminalColorTheme(id)
  if (spec.palette !== null && spec.mode !== 'auto') {
    return { mode: spec.mode, palette: spec.palette }
  }
  return isDark
    ? { mode: 'dark', palette: PODPILOT_MIDNIGHT }
    : { mode: 'light', palette: PODPILOT_DAYLIGHT }
}

export function resolveTerminalBackdropHex(id: TerminalColorThemeId, isDark: boolean): string {
  return resolveTerminalColorPalette(id, isDark).palette.background
}

export function resolveTerminalThemeSelection<T>(
  id: TerminalColorThemeId,
  isDark: boolean,
  hostCustomTheme?: T
): { mode: 'dark' | 'light'; theme: TerminalColorPalette } | T {
  if (id === 'auto' && hostCustomTheme !== undefined) {
    return hostCustomTheme
  }
  const resolved = resolveTerminalColorPalette(id, isDark)
  return { mode: resolved.mode, theme: resolved.palette }
}
