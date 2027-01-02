import { buildTerminalComposerSendPayload } from './terminal-composer-payload'

export type DirectImeModifiers = {
  readonly ctrl: boolean
  readonly alt: boolean
  readonly shift: boolean
}

export type DirectImeInsertResult = {
  readonly bytes: string
  readonly consumedModifiers: boolean
}

export type DirectImeDirection = 'up' | 'down' | 'left' | 'right'

const MAX_DELETE_REPEAT = 64
const DEFAULT_HARDWARE_DELETE_DEDUPE_MS = 40

function clampDeleteRepeat(length: number): number {
  if (!Number.isFinite(length) || length <= 0) {
    return 1
  }
  return Math.max(1, Math.min(MAX_DELETE_REPEAT, Math.floor(length)))
}

export function resolveDirectImeInsertText(
  text: string,
  modifiers: DirectImeModifiers,
  bracketedPasteMode: boolean,
  applyShift: (ch: string) => string,
  encodeCombo: (ch: string, ctrl: boolean, alt: boolean) => string
): DirectImeInsertResult {
  if (text.length === 0) {
    return { bytes: '', consumedModifiers: false }
  }

  if ((modifiers.ctrl || modifiers.alt || modifiers.shift) && text.length === 1) {
    const effective = modifiers.shift ? applyShift(text) : text
    if (modifiers.ctrl || modifiers.alt) {
      const combo = encodeCombo(effective, modifiers.ctrl, modifiers.alt)
      if (combo.length > 0) {
        return { bytes: combo, consumedModifiers: true }
      }
    } else if (modifiers.shift) {
      return { bytes: effective, consumedModifiers: true }
    }
  }

  if (text.includes('\n') || text.includes('\r')) {
    if (text === '\n' || text === '\r\n' || text === '\r') {
      return { bytes: '\r', consumedModifiers: false }
    }
    const built = buildTerminalComposerSendPayload(text, bracketedPasteMode, true)
    if (built.ok) {
      return { bytes: built.payload, consumedModifiers: false }
    }
    return { bytes: text.replace(/\r\n|\r|\n/g, '\r'), consumedModifiers: false }
  }

  return { bytes: text, consumedModifiers: false }
}

export function encodeDirectImeDeleteLeft(length: number): string {
  return '\x7f'.repeat(clampDeleteRepeat(length))
}

export function encodeDirectImeDeleteRight(length: number): string {
  return '\x1b[3~'.repeat(clampDeleteRepeat(length))
}

export function encodeDirectImeMoveCursor(direction: DirectImeDirection): string {
  switch (direction) {
    case 'up':
      return '\x1b[A'
    case 'down':
      return '\x1b[B'
    case 'left':
      return '\x1b[D'
    case 'right':
      return '\x1b[C'
  }
}

export function shouldIgnoreHardwareDeleteDuplicate(
  lastImeDeleteAtMs: number,
  nowMs: number,
  dedupeWindowMs: number = DEFAULT_HARDWARE_DELETE_DEDUPE_MS
): boolean {
  if (lastImeDeleteAtMs <= 0) {
    return false
  }
  const elapsed = nowMs - lastImeDeleteAtMs
  return elapsed >= 0 && elapsed < dedupeWindowMs
}
