export type TerminalModeSnapshot = {
  altScreen?: boolean
  applicationCursorKeysMode?: boolean
  mouseTrackingMode?: number
  kittyKeyboardFlags?: number
  modifyOtherKeys?: number
  bracketedPasteMode?: boolean
}

export type TuiQuickAction = {
  id: string
  label: string
  bytes: string
  primary?: boolean
  destructive?: boolean
  iconId?: string
}

/**
 * Protocol-agnostic key encoding for mobile terminal & Agent TUI interaction.
 * Zero dependency on `mobile/orca-mobile` so every backend (Orca, Herdr, tmux,
 * Rex, pure SSH) shares the same reliable encoding.
 */
export function encodeNamedTerminalKey(
  key: string,
  modes?: TerminalModeSnapshot,
  ctrl: boolean = false,
  alt: boolean = false
): string {
  const k = key.trim()
  if (k.length === 1 && ctrl) {
    const upper = k.toUpperCase().charCodeAt(0)
    if (upper >= 64 && upper <= 95) {
      const ch = String.fromCharCode(upper - 64)
      return alt ? `\x1b${ch}` : ch
    }
  }
  if (k.length === 1 && alt) {
    return `\x1b${k}`
  }
  const appCursor = modes?.applicationCursorKeysMode === true
  switch (k) {
    case 'enter':
      return '\r'
    case 'tab':
      return '\t'
    case 'shiftTab':
      return '\x1b[Z'
    case 'escape':
    case 'esc':
      return '\x1b'
    case 'backspace':
      return '\x7f'
    case 'ctrlC':
      return '\x03'
    case 'ctrlD':
      return '\x04'
    case 'ctrlZ':
      return '\x1a'
    case 'ctrlL':
      return '\x0c'
    case 'arrowUp':
      return appCursor ? '\x1bOA' : '\x1b[A'
    case 'arrowDown':
      return appCursor ? '\x1bOB' : '\x1b[B'
    case 'arrowRight':
      return appCursor ? '\x1bOC' : '\x1b[C'
    case 'arrowLeft':
      return appCursor ? '\x1bOD' : '\x1b[D'
    default:
      return k
  }
}

export function wrapBracketedPaste(text: string, bracketedPasteMode: boolean): string {
  // Strip raw ESC sequences that could spoof the closing bracketed paste marker
  const sanitized = text.split('\u001b[201~').join('')
  if (bracketedPasteMode) {
    return `\x1b[200~${sanitized}\x1b[201~`
  }
  return sanitized
}

/**
 * Context-aware one-tap TUI quick action chips shown above the terminal keyboard
 * when an Agent is active or waiting for user input (`needs_you`).
 */
export function buildAgentTuiQuickActions(
  agentType: string,
  state: string,
  needYouKind: string,
  isZh: boolean
): TuiQuickAction[] {
  const s = state.trim().toLowerCase()
  const kind = needYouKind.trim().toLowerCase()
  const agent = agentType.trim().toLowerCase()

  if (s === 'needs_you' || s === 'blocked' || s === 'waiting') {
    if (kind === 'permission' || kind === 'approval') {
      return [
        { id: 'approve', label: isZh ? '允许 y' : 'Allow y', bytes: 'y\r', primary: true },
        { id: 'deny', label: isZh ? '拒绝 n' : 'Deny n', bytes: 'n\r', destructive: true },
        { id: 'opt1', label: '1', bytes: '1\r' },
        { id: 'opt2', label: '2', bytes: '2\r' },
        { id: 'esc', label: 'Esc', bytes: '\x1b' },
        { id: 'enter', label: 'Enter', bytes: '\r' }
      ]
    }
    if (kind === 'question') {
      return [
        { id: 'opt1', label: '1', bytes: '1\r', primary: true },
        { id: 'opt2', label: '2', bytes: '2\r' },
        { id: 'opt3', label: '3', bytes: '3\r' },
        { id: 'up', label: '↑', bytes: '\x1b[A' },
        { id: 'down', label: '↓', bytes: '\x1b[B' },
        { id: 'enter', label: 'Enter', bytes: '\r' },
        { id: 'esc', label: 'Esc', bytes: '\x1b' }
      ]
    }
    return [
      { id: 'enter', label: 'Enter', bytes: '\r', primary: true },
      { id: 'opt1', label: '1', bytes: '1\r' },
      { id: 'opt2', label: '2', bytes: '2\r' },
      { id: 'tab', label: 'Tab', bytes: '\t' },
      { id: 'shiftTab', label: '⇧Tab', bytes: '\x1b[Z' },
      { id: 'esc', label: 'Esc', bytes: '\x1b' }
    ]
  }

  if (s === 'working' || s === 'running') {
    return [
      { id: 'esc', label: isZh ? '暂停 Esc' : 'Pause Esc', bytes: '\x1b' },
      { id: 'ctrlC', label: isZh ? '中断 ^C' : 'Stop ^C', bytes: '\x03', destructive: true },
      { id: 'shiftTab', label: '⇧Tab', bytes: '\x1b[Z' }
    ]
  }

  if (agent === 'claude' || agent === 'codex' || agent === 'opencode' || agent === 'antigravity') {
    return [
      { id: 'shiftTab', label: isZh ? '模式 ⇧Tab' : 'Mode ⇧Tab', bytes: '\x1b[Z' },
      { id: 'slash', label: '/', bytes: '/' },
      { id: 'tab', label: 'Tab', bytes: '\t' },
      { id: 'enter', label: 'Enter', bytes: '\r' },
      { id: 'esc', label: 'Esc', bytes: '\x1b' }
    ]
  }

  return []
}
