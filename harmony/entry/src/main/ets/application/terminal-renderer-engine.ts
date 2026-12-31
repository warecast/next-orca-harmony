export type TerminalRendererEngine = 'arkweb' | 'ghostty'

export const DEFAULT_TERMINAL_RENDERER_ENGINE: TerminalRendererEngine = 'arkweb'

export function normalizeTerminalRendererEngine(raw: string | undefined): TerminalRendererEngine {
  if (raw === 'ghostty') {
    return 'ghostty'
  }
  return 'arkweb'
}

export function parseHexColorToArgb(hex: string | undefined, fallbackArgb: number): number {
  if (!hex) {
    return fallbackArgb
  }
  const trimmed = hex.trim()
  if (!trimmed.startsWith('#')) {
    return fallbackArgb
  }
  const body = trimmed.slice(1)
  if (body.length === 6 && /^[0-9a-fA-F]{6}$/.test(body)) {
    return (0xff000000 | Number.parseInt(body, 16)) >>> 0
  }
  if (body.length === 8 && /^[0-9a-fA-F]{8}$/.test(body)) {
    return Number.parseInt(body, 16) >>> 0
  }
  if (body.length === 3 && /^[0-9a-fA-F]{3}$/.test(body)) {
    const r = body[0] + body[0]
    const g = body[1] + body[1]
    const b = body[2] + body[2]
    return (0xff000000 | Number.parseInt(r + g + b, 16)) >>> 0
  }
  return fallbackArgb
}

export function sanitizeGhosttySurfaceId(
  prefix: string,
  hostId: string,
  handle: string,
  seq: number
): string {
  const safeHost = hostId.replace(/[^a-zA-Z0-9_-]/g, '_').slice(0, 24)
  const safeHandle = handle.replace(/[^a-zA-Z0-9_-]/g, '_').slice(0, 24)
  return `${prefix}-${seq}-${safeHost}-${safeHandle}`
}

const GHOSTTY_THEME_MAP: Readonly<Record<string, string>> = {
  'tokyo-night': 'TokyoNight',
  'catppuccin-mocha': 'Catppuccin_Mocha',
  'catppuccin-latte': 'Catppuccin_Latte',
  dracula: 'Dracula',
  nord: 'Nord',
  'gruvbox-dark': 'Gruvbox_Dark',
  'solarized-light': 'iTerm2_Solarized_Light',
  'podpilot-midnight': 'TokyoNight',
  'podpilot-daylight': 'Aizen_Light'
}

export function resolveGhosttyThemeName(themeId: string, isDark: boolean): string {
  const mapped = GHOSTTY_THEME_MAP[themeId]
  if (mapped) {
    return mapped
  }
  return isDark ? 'Aizen_Dark' : 'Aizen_Light'
}
