export type HardwareKeyInput = {
  keyCode: number
  unicode?: number
  ctrl: boolean
  alt: boolean
  shift: boolean
}

export type HardwareKeyEncodeResult = {
  bytes: string
  interceptPreIme: boolean
  consumeDockModifiers: boolean
}

// Verified HarmonyOS KeyCode values from @ohos.multimodalInput.keyCode.d.ts.
const KEY_0 = 2000
const KEY_9 = 2009
const KEY_DPAD_UP = 2012
const KEY_DPAD_DOWN = 2013
const KEY_DPAD_LEFT = 2014
const KEY_DPAD_RIGHT = 2015
const KEY_A = 2017
const KEY_Z = 2042
const KEY_COMMA = 2043
const KEY_PERIOD = 2044
const KEY_ALT_LEFT = 2045
const KEY_ALT_RIGHT = 2046
const KEY_SHIFT_LEFT = 2047
const KEY_SHIFT_RIGHT = 2048
const KEY_TAB = 2049
const KEY_SPACE = 2050
const KEY_ENTER = 2054
const KEY_DEL = 2055
const KEY_GRAVE = 2056
const KEY_MINUS = 2057
const KEY_EQUALS = 2058
const KEY_LEFT_BRACKET = 2059
const KEY_RIGHT_BRACKET = 2060
const KEY_BACKSLASH = 2061
const KEY_SEMICOLON = 2062
const KEY_APOSTROPHE = 2063
const KEY_SLASH = 2064
const KEY_PAGE_UP = 2068
const KEY_PAGE_DOWN = 2069
const KEY_ESCAPE = 2070
const KEY_FORWARD_DEL = 2071
const KEY_CTRL_LEFT = 2072
const KEY_CTRL_RIGHT = 2073
const KEY_CAPS_LOCK = 2074
const KEY_MOVE_HOME = 2081
const KEY_MOVE_END = 2082
const KEY_INSERT = 2083
const KEY_F1 = 2090
const KEY_F12 = 2101
const KEY_NUMPAD_ENTER = 2119

const SHIFTED_DIGITS = ')!@#$%^&*('

const FUNCTION_KEY_SEQS: readonly string[] = [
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

const PUNCT_MAP: Record<number, readonly [string, string]> = {
  [KEY_COMMA]: [',', '<'],
  [KEY_PERIOD]: ['.', '>'],
  [KEY_GRAVE]: ['`', '~'],
  [KEY_MINUS]: ['-', '_'],
  [KEY_EQUALS]: ['=', '+'],
  [KEY_LEFT_BRACKET]: ['[', '{'],
  [KEY_RIGHT_BRACKET]: [']', '}'],
  [KEY_BACKSLASH]: ['\\', '|'],
  [KEY_SEMICOLON]: [';', ':'],
  [KEY_APOSTROPHE]: ["'", '"'],
  [KEY_SLASH]: ['/', '?']
}

const CSI_FINAL_KEYS: Record<number, string> = {
  [KEY_DPAD_UP]: 'A',
  [KEY_DPAD_DOWN]: 'B',
  [KEY_DPAD_RIGHT]: 'C',
  [KEY_DPAD_LEFT]: 'D',
  [KEY_MOVE_HOME]: 'H',
  [KEY_MOVE_END]: 'F'
}

const CSI_TILDE_KEYS: Record<number, number> = {
  [KEY_INSERT]: 2,
  [KEY_FORWARD_DEL]: 3,
  [KEY_PAGE_UP]: 5,
  [KEY_PAGE_DOWN]: 6
}

const CTRL_SYMBOL_BYTES: Record<string, string> = {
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
  '-': '\x1f',
  ' ': '\x00',
  '@': '\x00',
  '2': '\x00'
}

const NONE: HardwareKeyEncodeResult = {
  bytes: '',
  interceptPreIme: false,
  consumeDockModifiers: false
}

function isModifierOnlyKey(keyCode: number): boolean {
  return (
    keyCode === KEY_CTRL_LEFT ||
    keyCode === KEY_CTRL_RIGHT ||
    keyCode === KEY_ALT_LEFT ||
    keyCode === KEY_ALT_RIGHT ||
    keyCode === KEY_SHIFT_LEFT ||
    keyCode === KEY_SHIFT_RIGHT ||
    keyCode === KEY_CAPS_LOCK
  )
}

function xtermModParam(shift: boolean, alt: boolean, ctrl: boolean): number {
  return 1 + (shift ? 1 : 0) + (alt ? 2 : 0) + (ctrl ? 4 : 0)
}

function printableFromKeyCode(keyCode: number, shift: boolean): string {
  if (keyCode >= KEY_A && keyCode <= KEY_Z) {
    const base = 'a'.charCodeAt(0) + (keyCode - KEY_A)
    const ch = String.fromCharCode(base)
    return shift ? ch.toUpperCase() : ch
  }
  if (keyCode >= KEY_0 && keyCode <= KEY_9) {
    const idx = keyCode - KEY_0
    return shift ? SHIFTED_DIGITS[idx] : String(idx)
  }
  const punct = PUNCT_MAP[keyCode]
  if (punct) {
    return shift ? punct[1] : punct[0]
  }
  return ''
}

function ctrlByteForChar(ch: string): string {
  const lower = ch.toLowerCase()
  if (lower.length === 1 && lower >= 'a' && lower <= 'z') {
    return String.fromCharCode(lower.charCodeAt(0) - 96)
  }
  return CTRL_SYMBOL_BYTES[ch] ?? ''
}

export function encodeHarmonyHardwareKey(input: HardwareKeyInput): HardwareKeyEncodeResult {
  const { keyCode, ctrl, alt, shift } = input
  if (isModifierOnlyKey(keyCode)) {
    return NONE
  }

  if (keyCode === KEY_DEL) {
    return {
      bytes: alt ? '\x1b\x7f' : '\x7f',
      interceptPreIme: true,
      consumeDockModifiers: true
    }
  }
  if (keyCode === KEY_ENTER || keyCode === KEY_NUMPAD_ENTER) {
    return {
      bytes: alt ? '\x1b\r' : '\r',
      interceptPreIme: true,
      consumeDockModifiers: true
    }
  }
  if (keyCode === KEY_ESCAPE) {
    return {
      bytes: alt ? '\x1b\x1b' : '\x1b',
      interceptPreIme: true,
      consumeDockModifiers: true
    }
  }
  if (keyCode === KEY_TAB) {
    if (shift && !ctrl && !alt) {
      return { bytes: '\x1b[Z', interceptPreIme: true, consumeDockModifiers: true }
    }
    return {
      bytes: alt ? '\x1b\t' : '\t',
      interceptPreIme: true,
      consumeDockModifiers: true
    }
  }

  const csiFinal = CSI_FINAL_KEYS[keyCode]
  if (csiFinal !== undefined) {
    const mod = xtermModParam(shift, alt, ctrl)
    return {
      bytes: mod === 1 ? `\x1b[${csiFinal}` : `\x1b[1;${mod}${csiFinal}`,
      interceptPreIme: true,
      consumeDockModifiers: true
    }
  }

  const csiTilde = CSI_TILDE_KEYS[keyCode]
  if (csiTilde !== undefined) {
    const mod = xtermModParam(shift, alt, ctrl)
    return {
      bytes: mod === 1 ? `\x1b[${csiTilde}~` : `\x1b[${csiTilde};${mod}~`,
      interceptPreIme: true,
      consumeDockModifiers: true
    }
  }

  if (keyCode >= KEY_F1 && keyCode <= KEY_F12) {
    const seq = FUNCTION_KEY_SEQS[keyCode - KEY_F1]
    return {
      bytes: alt ? `\x1b${seq}` : seq,
      interceptPreIme: true,
      consumeDockModifiers: true
    }
  }

  if (keyCode === KEY_SPACE) {
    if (ctrl) {
      return {
        bytes: alt ? '\x1b\x00' : '\x00',
        interceptPreIme: true,
        consumeDockModifiers: true
      }
    }
    return {
      bytes: alt ? '\x1b ' : ' ',
      interceptPreIme: alt,
      consumeDockModifiers: alt
    }
  }

  const unicodeChar =
    typeof input.unicode === 'number' &&
    input.unicode >= 0x21 &&
    input.unicode !== 0x7f &&
    input.unicode <= 0x10ffff &&
    (input.unicode < 0xd800 || input.unicode > 0xdfff)
      ? String.fromCodePoint(input.unicode)
      : ''
  const ch = unicodeChar.length > 0 ? unicodeChar : printableFromKeyCode(keyCode, shift)
  if (ch.length === 0) {
    return NONE
  }

  if (ctrl) {
    const ctrlByte = ctrlByteForChar(ch)
    if (ctrlByte.length > 0) {
      return {
        bytes: alt ? `\x1b${ctrlByte}` : ctrlByte,
        interceptPreIme: true,
        consumeDockModifiers: true
      }
    }
  }

  if (alt) {
    return {
      bytes: `\x1b${ch}`,
      interceptPreIme: true,
      consumeDockModifiers: true
    }
  }

  return {
    bytes: ch,
    interceptPreIme: false,
    consumeDockModifiers: shift
  }
}

export function isComposerSendShortcut(input: {
  keyCode: number
  ctrl: boolean
  alt: boolean
  shift: boolean
}): boolean {
  return (
    (input.keyCode === KEY_ENTER || input.keyCode === KEY_NUMPAD_ENTER) &&
    input.ctrl &&
    !input.alt &&
    !input.shift
  )
}
