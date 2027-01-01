export const WIDE_DOCK_MIN_WIDTH_VP: number = 560
export const WIDE_DRAWER_MIN_WIDTH_VP: number = 640
export const WIDE_DRAWER_MAX_WIDTH_VP: number = 720
export const WIDE_INPUT_MAX_WIDTH_VP: number = 760

export const COMPACT_DOCK_KEYS: string[] = ['ctrl', 'escape', 'tab', 'dpad']
export const COMPACT_KEYBOARD_KEYS: string[] = ['ctrl', 'escape', 'tab', 'dpad']

// Preserves the compact core keys on the left while surfacing high-frequency
// terminal & AI-CLI keys on wide screens without scrolling on tablet landscape.
export const DEFAULT_WIDE_DOCK_KEYS: string[] = [
  'ctrl',
  'escape',
  'tab',
  'shiftTab',
  'dpad',
  'shift',
  'alt',
  'ctrlC',
  'ctrlL',
  'ctrlR',
  'ctrlD',
  'arrowUp',
  'arrowDown',
  'arrowLeft',
  'arrowRight',
  'home',
  'end'
]

export const WIDE_DOCK_KEY_POOL: string[] = [
  'ctrl',
  'escape',
  'tab',
  'shiftTab',
  'dpad',
  'shift',
  'alt',
  'ctrlC',
  'ctrlD',
  'ctrlL',
  'ctrlR',
  'ctrlZ',
  'ctrlA',
  'ctrlE',
  'ctrlW',
  'ctrlU',
  'arrowUp',
  'arrowDown',
  'arrowLeft',
  'arrowRight',
  'home',
  'end',
  'pageUp',
  'pageDown',
  'backspace',
  'delete',
  'enter',
  'space',
  'insert',
  'f1',
  'f2',
  'f3',
  'f4',
  'f5',
  'f6',
  'f7',
  'f8',
  'f9',
  'f10',
  'f11',
  'f12'
]

const SHORT_KEY_LABELS: Record<string, string> = {
  ctrl: 'Ctrl',
  escape: 'Esc',
  tab: 'Tab',
  shiftTab: '⇧Tab',
  dpad: 'D-Pad',
  shift: 'Shift',
  alt: 'Alt',
  ctrlC: '^C',
  ctrlD: '^D',
  ctrlL: '^L',
  ctrlR: '^R',
  ctrlZ: '^Z',
  ctrlA: '^A',
  ctrlE: '^E',
  ctrlW: '^W',
  ctrlU: '^U',
  arrowUp: '↑',
  arrowDown: '↓',
  arrowLeft: '←',
  arrowRight: '→',
  home: 'Home',
  end: 'End',
  pageUp: 'PgUp',
  pageDown: 'PgDn',
  backspace: '⌫',
  delete: 'Del',
  enter: '↵',
  space: 'Space',
  insert: 'Ins',
  f1: 'F1',
  f2: 'F2',
  f3: 'F3',
  f4: 'F4',
  f5: 'F5',
  f6: 'F6',
  f7: 'F7',
  f8: 'F8',
  f9: 'F9',
  f10: 'F10',
  f11: 'F11',
  f12: 'F12'
}

export type TerminalDockLayout = {
  isWideDock: boolean
  isWideDrawer: boolean
  compactKeyboardRow: boolean
  showSmartRailInline: boolean
  drawerMaxWidthVp: number
  inputMaxWidthVp: number
  shortcutColumns: number
  keyColumns: number
  functionKeyColumns: number
  stripKeys: string[]
}

export function isValidWideDockKey(id: string): boolean {
  return WIDE_DOCK_KEY_POOL.includes(id)
}

export function sanitizeWideDockKeys(raw: string[] | undefined): string[] {
  if (!raw || raw.length === 0) {
    return []
  }
  const seen: Set<string> = new Set<string>()
  const out: string[] = []
  for (const id of raw) {
    if (typeof id === 'string' && isValidWideDockKey(id) && !seen.has(id)) {
      seen.add(id)
      out.push(id)
    }
  }
  return out
}

export function resolveWideDockKeys(configured: string[] | undefined): string[] {
  const clean = sanitizeWideDockKeys(configured)
  return clean.length > 0 ? clean : DEFAULT_WIDE_DOCK_KEYS.slice()
}

export function toggleWideDockKeySelection(
  configured: string[] | undefined,
  keyId: string,
  enabled: boolean
): string[] {
  if (!isValidWideDockKey(keyId)) {
    return sanitizeWideDockKeys(configured)
  }
  const current = resolveWideDockKeys(configured)
  const selected: Set<string> = new Set<string>(current)
  if (enabled) {
    selected.add(keyId)
  } else {
    // Keep at least one key pinned so empty list stays reserved for "default preset".
    if (selected.size <= 1 && selected.has(keyId)) {
      return current
    }
    selected.delete(keyId)
  }
  const ordered: string[] = []
  for (const id of WIDE_DOCK_KEY_POOL) {
    if (selected.has(id)) {
      ordered.push(id)
    }
  }
  return ordered
}

export function isWideDockDefaultSelection(configured: string[] | undefined): boolean {
  const clean = sanitizeWideDockKeys(configured)
  if (clean.length === 0) {
    return true
  }
  if (clean.length !== DEFAULT_WIDE_DOCK_KEYS.length) {
    return false
  }
  for (let i = 0; i < clean.length; i++) {
    if (clean[i] !== DEFAULT_WIDE_DOCK_KEYS[i]) {
      return false
    }
  }
  return true
}

export function dockShortKeyLabel(id: string): string | undefined {
  return SHORT_KEY_LABELS[id]
}

export function resolveTerminalDockLayout(
  effectiveWidthVp: number,
  wideDockExpanded: boolean,
  wideDockKeys: string[] | undefined,
  hiddenKeys: string[],
  keyboardVisible: boolean = false
): TerminalDockLayout {
  const safeWidth = Number.isFinite(effectiveWidthVp) && effectiveWidthVp > 0 ? effectiveWidthVp : 0
  const isWideDock = wideDockExpanded && safeWidth >= WIDE_DOCK_MIN_WIDTH_VP
  const isWideDrawer = safeWidth >= WIDE_DRAWER_MIN_WIDTH_VP
  const compactKeyboardRow = Boolean(
    keyboardVisible && !isWideDock && (safeWidth === 0 || safeWidth < WIDE_DRAWER_MIN_WIDTH_VP)
  )
  const showSmartRailInline = !compactKeyboardRow
  const baseKeys = isWideDock
    ? resolveWideDockKeys(wideDockKeys)
    : compactKeyboardRow
      ? COMPACT_KEYBOARD_KEYS
      : COMPACT_DOCK_KEYS
  const stripKeys = baseKeys.filter((id: string) => !hiddenKeys.includes(id))

  return {
    isWideDock,
    isWideDrawer,
    compactKeyboardRow,
    showSmartRailInline,
    drawerMaxWidthVp: isWideDrawer ? WIDE_DRAWER_MAX_WIDTH_VP : 0,
    inputMaxWidthVp: isWideDrawer ? WIDE_INPUT_MAX_WIDTH_VP : 0,
    shortcutColumns: isWideDrawer ? 5 : 3,
    keyColumns: isWideDrawer ? 6 : 4,
    functionKeyColumns: isWideDrawer ? 6 : 4,
    stripKeys
  }
}

export function formatAdaptiveHostPath(
  hostName: string,
  rawPath: string,
  availableWidthVp: number
): string {
  const host = hostName.trim()
  const path = rawPath.trim()
  if (host.length === 0 && path.length === 0) {
    return ''
  }
  if (path.length === 0) {
    return host
  }
  const width = Number.isFinite(availableWidthVp) && availableWidthVp > 0 ? availableWidthVp : 240
  const maxChars = Math.max(12, Math.floor(width / 6))
  const prefix = host.length > 0 ? `${host} · ` : ''
  if (prefix.length + path.length <= maxChars) {
    return `${prefix}${path}`
  }
  const parts = path.split('/').filter((segment: string) => segment.length > 0)
  if (parts.length === 0) {
    return `${prefix}${path}`
  }
  const pathBudget = maxChars - prefix.length
  const lastIdx = parts.length - 1
  const leaf = parts[lastIdx]
  const kept: string[] = [leaf]
  let usedLen = leaf.length
  for (let i = parts.length - 2; i >= 0; i--) {
    const nextLen = parts[i].length + 1 + usedLen
    const ellipsisCost = i > 0 ? 2 : 0
    if (nextLen + ellipsisCost > pathBudget) {
      break
    }
    kept.unshift(parts[i])
    usedLen = nextLen
  }
  const fittedPath = kept.length < parts.length ? `…/${kept.join('/')}` : path
  return `${prefix}${fittedPath}`
}
