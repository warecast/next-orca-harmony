export type SoftKeyboardModifierState = 'off' | 'armed' | 'locked'

export type SoftKeyboardModifiers = {
  ctrl: SoftKeyboardModifierState
  shift: SoftKeyboardModifierState
  alt: SoftKeyboardModifierState
  fn: SoftKeyboardModifierState
}

export type SoftKeySpec = {
  id: string
  label: string
  shiftLabel?: string
  fnLabel?: string
  flex?: number
  kind?: 'char' | 'control' | 'modifier' | 'arrow' | 'enter' | 'space' | 'layer'
}

export type SoftKeyEncodeResult = {
  bytes: string
  consumeOneShot: boolean
}

export function defaultSoftKeyboardModifiers(): SoftKeyboardModifiers {
  return { ctrl: 'off', shift: 'off', alt: 'off', fn: 'off' }
}

export function toggleSoftModifier(
  state: SoftKeyboardModifierState,
  doubleTap: boolean = false
): SoftKeyboardModifierState {
  if (doubleTap) {
    return state === 'locked' ? 'off' : 'locked'
  }
  if (state === 'off') {
    return 'armed'
  }
  return 'off'
}

export function consumeArmedSoftModifiers(mods: SoftKeyboardModifiers): SoftKeyboardModifiers {
  return {
    ctrl: mods.ctrl === 'armed' ? 'off' : mods.ctrl,
    shift: mods.shift === 'armed' ? 'off' : mods.shift,
    alt: mods.alt === 'armed' ? 'off' : mods.alt,
    fn: mods.fn === 'armed' ? 'off' : mods.fn
  }
}

export function isSoftModifierActive(state: SoftKeyboardModifierState): boolean {
  return state === 'armed' || state === 'locked'
}

export function activeSoftModifierLabel(mods: SoftKeyboardModifiers): string {
  const parts: string[] = []
  if (isSoftModifierActive(mods.ctrl)) {
    parts.push(mods.ctrl === 'locked' ? 'Ctrl*' : 'Ctrl')
  }
  if (isSoftModifierActive(mods.shift)) {
    parts.push(mods.shift === 'locked' ? 'Shift*' : 'Shift')
  }
  if (isSoftModifierActive(mods.alt)) {
    parts.push(mods.alt === 'locked' ? 'Alt*' : 'Alt')
  }
  if (isSoftModifierActive(mods.fn)) {
    parts.push(mods.fn === 'locked' ? 'Fn*' : 'Fn')
  }
  return parts.join('+')
}

export const AGENT_GRID_ROWS: readonly (readonly SoftKeySpec[])[] = [
  [
    { id: 'escape', label: 'Esc', kind: 'control' },
    { id: 'tab', label: 'Tab', kind: 'control' },
    { id: 'backspace', label: '⌫', kind: 'control' }
  ],
  [
    { id: 'arrowLeft', label: '←', kind: 'arrow' },
    { id: 'arrowUp', label: '↑', kind: 'arrow' },
    { id: 'arrowRight', label: '→', kind: 'arrow' }
  ],
  [
    { id: 'shiftTab', label: '⇧Tab', kind: 'control' },
    { id: 'arrowDown', label: '↓', kind: 'arrow' },
    { id: 'enter', label: 'Enter', kind: 'enter' }
  ]
]

export const TERMINAL_UTILITY_ROW: readonly SoftKeySpec[] = [
  { id: 'escape', label: 'Esc', kind: 'control' },
  { id: 'tab', label: 'Tab', kind: 'control' },
  { id: 'home', label: 'Home', kind: 'control' },
  { id: 'end', label: 'End', kind: 'control' },
  { id: 'pageUp', label: 'PgUp', kind: 'control' },
  { id: 'pageDown', label: 'PgDn', kind: 'control' },
  { id: 'delete', label: 'Del', kind: 'control' }
]

function rowSpecs(chars: string, shift?: string, fn?: string[]): SoftKeySpec[] {
  const out: SoftKeySpec[] = []
  for (let i = 0; i < chars.length; i++) {
    const ch = chars[i]
    out.push({
      id: ch,
      label: ch,
      shiftLabel: shift ? shift[i] : ch.toUpperCase(),
      fnLabel: fn ? fn[i] : undefined,
      kind: 'char'
    })
  }
  return out
}

export const TERMINAL_NUMBER_ROW: readonly SoftKeySpec[] = rowSpecs('1234567890', '!@#$%^&*()', [
  'F1',
  'F2',
  'F3',
  'F4',
  'F5',
  'F6',
  'F7',
  'F8',
  'F9',
  'F10'
])

export const TERMINAL_QWERTY_ROWS: readonly (readonly SoftKeySpec[])[] = [
  rowSpecs('qwertyuiop'),
  rowSpecs('asdfghjkl'),
  [
    { id: 'shift', label: '⇧', flex: 1.35, kind: 'modifier' },
    ...rowSpecs('zxcvbnm'),
    { id: 'backspace', label: '⌫', flex: 1.35, kind: 'control' }
  ]
]

export const TERMINAL_SYMBOL_ROWS: readonly (readonly SoftKeySpec[])[] = [
  rowSpecs('-_=+/\\|:;~'),
  rowSpecs('[]{}()<>`'),
  [
    { id: 'layer_abc', label: 'abc', flex: 1.4, kind: 'layer' },
    ...rowSpecs('\'",.?!@'),
    { id: 'backspace', label: '⌫', flex: 1.4, kind: 'control' }
  ]
]

export const TERMINAL_BOTTOM_ROW: readonly SoftKeySpec[] = [
  { id: 'ctrl', label: 'Ctrl', flex: 1.15, kind: 'modifier' },
  { id: 'alt', label: 'Alt', flex: 1, kind: 'modifier' },
  { id: 'fn', label: 'Fn', flex: 0.9, kind: 'modifier' },
  { id: 'layer_sym', label: '#+=', flex: 1.1, kind: 'layer' },
  { id: 'space', label: '␣', flex: 1.9, kind: 'space' },
  { id: 'arrowLeft', label: '←', flex: 0.9, kind: 'arrow' },
  { id: 'arrowDown', label: '↓', flex: 0.9, kind: 'arrow' },
  { id: 'arrowUp', label: '↑', flex: 0.9, kind: 'arrow' },
  { id: 'arrowRight', label: '→', flex: 0.9, kind: 'arrow' },
  { id: 'enter', label: '↵', flex: 1.15, kind: 'enter' }
]

const SHIFT_FROM = "1234567890-=[]\\;',./`"
const SHIFT_TO = '!@#$%^&*()_+{}|:"<>?~'

const FN_KEYS = '1234567890-='
const FN_SEQS: readonly string[] = [
  '\x1bOP',
  '\x1bOQ',
  '\x1bOR',
  '\x1bOS',
  '\x1b[15~',
  '\x1b[17~',
  '\x1b[18~',
  '\x1b[19~',
  '\x1b[20~',
  '\x1b[21~',
  '\x1b[23~',
  '\x1b[24~'
]
const CSI_FINAL_MAP: Record<string, string> = {
  arrowUp: 'A',
  arrowDown: 'B',
  arrowRight: 'C',
  arrowLeft: 'D',
  home: 'H',
  end: 'F'
}
const CSI_TILDE_MAP: Record<string, number> = { insert: 2, delete: 3, pageUp: 5, pageDown: 6 }
const CTRL_MAP: Record<string, string> = {
  '[': '\x1b',
  '3': '\x1b',
  '\\': '\x1c',
  '4': '\x1c',
  ']': '\x1d',
  '5': '\x1d',
  '^': '\x1e',
  '6': '\x1e',
  _: '\x1f',
  '7': '\x1f',
  '/': '\x1f',
  ' ': '\x00',
  '@': '\x00',
  '2': '\x00'
}

function modifierParam(shift: boolean, alt: boolean, ctrl: boolean): number {
  return 1 + (shift ? 1 : 0) + (alt ? 2 : 0) + (ctrl ? 4 : 0)
}

function ctrlByteForChar(ch: string): string {
  const lower = ch.toLowerCase()
  if (lower.length === 1 && lower >= 'a' && lower <= 'z') {
    return String.fromCharCode(lower.charCodeAt(0) - 96)
  }
  return CTRL_MAP[ch] ?? ''
}

function fnSeqForKey(keyId: string): string | undefined {
  const idx = FN_KEYS.indexOf(keyId)
  return idx !== -1 ? FN_SEQS[idx] : undefined
}

function shiftChar(ch: string): string {
  if (ch >= 'a' && ch <= 'z') {
    return ch.toUpperCase()
  }
  const idx = SHIFT_FROM.indexOf(ch)
  return idx !== -1 ? SHIFT_TO[idx] : ch
}

export function encodeSoftKeyboardKey(
  keyId: string,
  mods: SoftKeyboardModifiers
): SoftKeyEncodeResult {
  const ctrl = isSoftModifierActive(mods.ctrl)
  const shift = isSoftModifierActive(mods.shift)
  const alt = isSoftModifierActive(mods.alt)
  const fn = isSoftModifierActive(mods.fn)

  if (keyId === 'ctrl' || keyId === 'shift' || keyId === 'alt' || keyId === 'fn') {
    return { bytes: '', consumeOneShot: false }
  }
  if (keyId === 'layer_sym' || keyId === 'layer_abc') {
    return { bytes: '', consumeOneShot: false }
  }

  if (fn) {
    const fnSeq = fnSeqForKey(keyId)
    if (fnSeq !== undefined) {
      return { bytes: alt ? `\x1b${fnSeq}` : fnSeq, consumeOneShot: true }
    }
  }

  if (keyId === 'escape') {
    return { bytes: alt ? '\x1b\x1b' : '\x1b', consumeOneShot: true }
  }
  if (keyId === 'tab') {
    if (shift && !ctrl && !alt) {
      return { bytes: '\x1b[Z', consumeOneShot: true }
    }
    return { bytes: alt ? '\x1b\t' : '\t', consumeOneShot: true }
  }
  if (keyId === 'shiftTab') {
    return { bytes: '\x1b[Z', consumeOneShot: true }
  }
  if (keyId === 'backspace') {
    return { bytes: alt ? '\x1b\x7f' : '\x7f', consumeOneShot: true }
  }
  if (keyId === 'enter') {
    return { bytes: alt ? '\x1b\r' : '\r', consumeOneShot: true }
  }
  if (keyId === 'space') {
    if (ctrl) {
      return { bytes: alt ? '\x1b\x00' : '\x00', consumeOneShot: true }
    }
    return { bytes: alt ? '\x1b ' : ' ', consumeOneShot: true }
  }

  const csiFinal = CSI_FINAL_MAP[keyId]
  if (csiFinal !== undefined) {
    const mod = modifierParam(shift, alt, ctrl)
    return {
      bytes: mod === 1 ? `\x1b[${csiFinal}` : `\x1b[1;${mod}${csiFinal}`,
      consumeOneShot: true
    }
  }

  const csiTilde = CSI_TILDE_MAP[keyId]
  if (csiTilde !== undefined) {
    const mod = modifierParam(shift, alt, ctrl)
    return {
      bytes: mod === 1 ? `\x1b[${csiTilde}~` : `\x1b[${csiTilde};${mod}~`,
      consumeOneShot: true
    }
  }

  if (keyId.length === 1) {
    if (ctrl) {
      const ctrlByte = ctrlByteForChar(keyId)
      if (ctrlByte.length > 0) {
        return { bytes: alt ? `\x1b${ctrlByte}` : ctrlByte, consumeOneShot: true }
      }
    }
    const shifted = shift ? shiftChar(keyId) : keyId
    return { bytes: alt ? `\x1b${shifted}` : shifted, consumeOneShot: true }
  }

  return { bytes: '', consumeOneShot: false }
}

export function resolveSoftKeyDisplayLabel(spec: SoftKeySpec, mods: SoftKeyboardModifiers): string {
  if (isSoftModifierActive(mods.fn) && spec.fnLabel !== undefined) {
    return spec.fnLabel
  }
  if (isSoftModifierActive(mods.shift) && spec.shiftLabel !== undefined) {
    return spec.shiftLabel
  }
  return spec.label
}

export type QuickPhraseStarter = {
  label: string
  sequence: string
  enter: boolean
}

export const QUICK_PHRASE_STARTERS: readonly QuickPhraseStarter[] = [
  { label: '/btw', sequence: '/btw ', enter: false },
  { label: '/compact', sequence: '/compact', enter: true },
  { label: 'git status', sequence: 'git status', enter: true },
  { label: '继续', sequence: '继续', enter: true }
]
