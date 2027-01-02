import { decodeOsc52ClipboardText } from './osc52-clipboard'
import type { OscNotificationEvent } from './terminal-osc-notify'
export { parseOscNotificationPayload } from './terminal-osc-notify'
export type { OscNotificationEvent } from './terminal-osc-notify'

export type Osc7501State = 'idle' | 'working' | 'blocked' | 'finished' | 'failed'

export type Osc7501StatusEvent = {
  state: Osc7501State
  kind: string
  msg: string
  title: string
  app: string
  id: string
  progress?: number
  cleared?: boolean
  observedAt: number
}

const MAX_OSC7501_BYTES = 4096
const MAX_OSC7501_ID_CHARS = 128
const MAX_OSC7501_APP_CHARS = 32
const MAX_OSC7501_TITLE_BYTES = 192
const MAX_OSC7501_MSG_BYTES = 2048
const B64_CANDIDATE_RE = /^[A-Za-z0-9+/]+={0,2}$/
const APP_NAME_RE = /^[A-Za-z0-9_.+-]{1,32}$/

function hasControlChar(text: string): boolean {
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i)
    if (code <= 0x1f || code === 0x7f) {
      return true
    }
  }
  return false
}

export type Osc7577ResumeEvent = {
  payload: string
  observedAt: number
}

export type Osc52ClipboardEvent = {
  selection: string
  base64: string
  observedAt: number
}

export type OscTitleEvent = {
  code: '0' | '2'
  title: string
  observedAt: number
}

export type TerminalOscCallbacks = {
  onStatus?: (ev: Osc7501StatusEvent) => void
  onResume?: (ev: Osc7577ResumeEvent) => void
  onClipboard?: (ev: Osc52ClipboardEvent) => void
  onTitle?: (ev: OscTitleEvent) => void
  onNotification?: (ev: OscNotificationEvent) => void
}

export type OscAttentionBucket = 'needs_you' | 'working' | 'error' | 'done' | 'idle'

export const OSC_ESC = '\x1b'
export const OSC_BEL = '\x07'
export const OSC_DCS_TMUX_PREFIX = '\x1bPtmux;'

function normalizeOsc7501State(raw: string): Osc7501State | null {
  const s = raw.trim().toLowerCase()
  if (s === 'idle') {
    return 'idle'
  }
  if (s === 'working' || s === 'running' || s === 'busy' || s === 'thinking') {
    return 'working'
  }
  if (
    s === 'blocked' ||
    s === 'waiting' ||
    s === 'needs_you' ||
    s === 'needs-you' ||
    s === 'permission' ||
    s === 'approval' ||
    s === 'question'
  ) {
    return 'blocked'
  }
  if (s === 'finished' || s === 'done' || s === 'completed' || s === 'ok') {
    return 'finished'
  }
  if (s === 'failed' || s === 'error') {
    return 'failed'
  }
  return null
}

export function osc7501StateToAttention(state: Osc7501State): OscAttentionBucket {
  if (state === 'blocked') {
    return 'needs_you'
  }
  if (state === 'working') {
    return 'working'
  }
  if (state === 'failed') {
    return 'error'
  }
  if (state === 'finished') {
    return 'done'
  }
  return 'idle'
}

function utf8ByteLength(text: string): number {
  let bytes = 0
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i)
    if (code <= 0x7f) {
      bytes += 1
    } else if (code <= 0x7ff) {
      bytes += 2
    } else if (code >= 0xd800 && code <= 0xdbff && i + 1 < text.length) {
      bytes += 4
      i += 1
    } else {
      bytes += 3
    }
  }
  return bytes
}

function decodeOsc7501TextField(
  raw: string,
  maxDecodedBytes: number,
  preferBase64: boolean
): string | null {
  if (raw.length === 0) {
    return ''
  }
  if (preferBase64 && B64_CANDIDATE_RE.test(raw) && raw.length % 4 === 0) {
    const decoded = decodeOsc52ClipboardText(raw)
    if (decoded !== null && !hasControlChar(decoded)) {
      return utf8ByteLength(decoded) <= maxDecodedBytes ? decoded : null
    }
  }
  if (hasControlChar(raw) || utf8ByteLength(raw) > maxDecodedBytes) {
    return null
  }
  return raw
}

export function parseOsc7501Payload(body: string, nowMs: number = 0): Osc7501StatusEvent | null {
  const trimmed = body.trim()
  if (trimmed.length === 0 || utf8ByteLength(trimmed) > MAX_OSC7501_BYTES) {
    return null
  }
  let state: Osc7501State | null = null
  let cleared = false
  let kind = ''
  let msg = ''
  let title = ''
  let app = ''
  let id = ''
  let progress: number | undefined = undefined
  const usesLegacySemicolon = trimmed.includes(';')
  const preferBase64 = !usesLegacySemicolon
  const parts = usesLegacySemicolon
    ? trimmed.split(';')
    : trimmed.split(/:(?=[A-Za-z_][A-Za-z0-9_]{0,15}=)/)
  for (let i = 0; i < parts.length; i++) {
    const part = parts[i]
    const eqIdx = part.indexOf('=')
    if (eqIdx <= 0) {
      if (i === 0) {
        if (part.trim().toLowerCase() === 'clear') {
          state = 'idle'
          cleared = true
        } else {
          state = normalizeOsc7501State(part)
        }
      }
      continue
    }
    const key = part.slice(0, eqIdx).trim().toLowerCase()
    if (key.length > 16) {
      continue
    }
    const value = part.slice(eqIdx + 1)
    if (key === 'state' || key === 'status') {
      if (value.trim().toLowerCase() === 'clear') {
        state = 'idle'
        cleared = true
      } else {
        cleared = false
        state = normalizeOsc7501State(value)
      }
    } else if (key === 'kind') {
      kind = value.trim()
    } else if (key === 'msg' || key === 'message') {
      const decoded = decodeOsc7501TextField(value, MAX_OSC7501_MSG_BYTES, preferBase64)
      if (decoded === null) {
        return null
      }
      msg = decoded
    } else if (key === 'title') {
      const decoded = decodeOsc7501TextField(value, MAX_OSC7501_TITLE_BYTES, preferBase64)
      if (decoded === null) {
        return null
      }
      title = decoded
    } else if (key === 'app') {
      const candidate = value.trim()
      if (candidate.length <= MAX_OSC7501_APP_CHARS && APP_NAME_RE.test(candidate)) {
        app = candidate
      }
    } else if (key === 'id') {
      const candidate = value.trim()
      if (candidate.length > 0 && candidate.length <= MAX_OSC7501_ID_CHARS) {
        id = candidate
      }
    } else if (key === 'progress') {
      if (/^\d{1,3}$/.test(value.trim())) {
        const num = Number.parseInt(value.trim(), 10)
        if (num >= 0 && num <= 100) {
          progress = num
        }
      }
    }
  }
  if (state === null) {
    return null
  }
  const ev: Osc7501StatusEvent = {
    state,
    kind,
    msg,
    title,
    app,
    id,
    observedAt: nowMs
  }
  if (progress !== undefined && (state === 'working' || state === 'blocked')) {
    ev.progress = progress
  }
  if (cleared) {
    ev.cleared = true
  }
  return ev
}

export function unwrapTmuxDcsPassthrough(chunk: string): string {
  if (!chunk.includes(OSC_DCS_TMUX_PREFIX)) {
    return chunk
  }
  let out = ''
  let i = 0
  while (i < chunk.length) {
    const start = chunk.indexOf(OSC_DCS_TMUX_PREFIX, i)
    if (start === -1) {
      out += chunk.slice(i)
      break
    }
    out += chunk.slice(i, start)
    let cursor = start + OSC_DCS_TMUX_PREFIX.length
    let inner = ''
    let closed = false
    while (cursor < chunk.length) {
      const ch = chunk[cursor]
      if (ch === OSC_ESC && cursor + 1 < chunk.length) {
        const next = chunk[cursor + 1]
        if (next === OSC_ESC) {
          inner += OSC_ESC
          cursor += 2
          continue
        }
        if (next === '\\') {
          cursor += 2
          closed = true
          break
        }
      }
      inner += ch
      cursor += 1
    }
    if (!closed) {
      out += chunk.slice(start)
      break
    }
    out += inner
    i = cursor
  }
  return out
}
