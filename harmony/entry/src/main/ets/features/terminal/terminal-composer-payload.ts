export const TERMINAL_COMPOSER_MAX_BYTES: number = 256 * 1024
// Match src/shared/terminal/input/terminal-bracketed-paste-text.ts UNFRAMED_AGENT_INPUT_MAX_BYTES.
export const TERMINAL_UNFRAMED_INPUT_MAX_BYTES: number = 512

export const TERMINAL_BRACKETED_PASTE_START: string = '\u001b[200~'
export const TERMINAL_BRACKETED_PASTE_END: string = '\u001b[201~'

export type TerminalComposerPayloadResult = {
  readonly ok: boolean
  readonly payload: string
  readonly bracketed: boolean
  readonly reason: 'ok' | 'empty' | 'too-large'
}

export function utf8ByteLength(text: string): number {
  let bytes = 0
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i)
    if (code <= 0x7f) {
      bytes += 1
    } else if (code <= 0x7ff) {
      bytes += 2
    } else if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length) {
      const next = text.charCodeAt(i + 1)
      if (next >= 0xdc00 && next <= 0xdfff) {
        bytes += 4
        i += 1
      } else {
        bytes += 3
      }
    } else {
      bytes += 3
    }
  }
  return bytes
}

export function normalizeComposerLineEndings(text: string): string {
  return text.replace(/\r?\n/g, '\r')
}

export function sanitizeBracketedPayloadText(text: string): string {
  const esc = '\u001b'
  let idx = text.indexOf(esc)
  if (idx === -1) {
    return text
  }
  let out = ''
  let start = 0
  while (idx !== -1) {
    out += `${text.slice(start, idx)}\u241b`
    start = idx + 1
    idx = text.indexOf(esc, start)
  }
  return out + text.slice(start)
}

export function wrapComposerBracketedPaste(text: string): string {
  const normalized = normalizeComposerLineEndings(text)
  return (
    TERMINAL_BRACKETED_PASTE_START +
    sanitizeBracketedPayloadText(normalized) +
    TERMINAL_BRACKETED_PASTE_END
  )
}

export function buildTerminalComposerSendPayload(
  text: string,
  bracketedPasteMode: boolean,
  forcePaste: boolean = false
): TerminalComposerPayloadResult {
  if (text.length === 0) {
    return { ok: false, payload: '', bracketed: false, reason: 'empty' }
  }
  const hasLineBreak = text.includes('\n') || text.includes('\r')
  const rawBytes = utf8ByteLength(text)
  const shouldBracket =
    bracketedPasteMode &&
    (forcePaste || hasLineBreak || rawBytes > TERMINAL_UNFRAMED_INPUT_MAX_BYTES)

  const payload = shouldBracket
    ? wrapComposerBracketedPaste(text)
    : hasLineBreak || forcePaste
      ? normalizeComposerLineEndings(text)
      : text

  if (utf8ByteLength(payload) > TERMINAL_COMPOSER_MAX_BYTES) {
    return { ok: false, payload: '', bracketed: shouldBracket, reason: 'too-large' }
  }
  return { ok: true, payload: payload, bracketed: shouldBracket, reason: 'ok' }
}
