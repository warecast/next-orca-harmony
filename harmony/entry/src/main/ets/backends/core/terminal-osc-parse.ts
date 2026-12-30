export type Osc7501State = 'idle' | 'working' | 'blocked' | 'finished' | 'failed'

export type Osc7501StatusEvent = {
  state: Osc7501State
  kind: string
  msg: string
  observedAt: number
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

export type TerminalOscCallbacks = {
  onStatus?: (ev: Osc7501StatusEvent) => void
  onResume?: (ev: Osc7577ResumeEvent) => void
  onClipboard?: (ev: Osc52ClipboardEvent) => void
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

export function parseOsc7501Payload(body: string, nowMs: number = 0): Osc7501StatusEvent | null {
  const trimmed = body.trim()
  if (trimmed.length === 0) {
    return null
  }
  let state: Osc7501State | null = null
  let kind = ''
  let msg = ''
  const parts = trimmed.split(';')
  for (let i = 0; i < parts.length; i++) {
    const part = parts[i]
    const eqIdx = part.indexOf('=')
    if (eqIdx <= 0) {
      if (i === 0) {
        state = normalizeOsc7501State(part)
      }
      continue
    }
    const key = part.slice(0, eqIdx).trim().toLowerCase()
    const value = part.slice(eqIdx + 1)
    if (key === 'state' || key === 'status') {
      state = normalizeOsc7501State(value)
    } else if (key === 'kind') {
      kind = value.trim()
    } else if (key === 'msg' || key === 'message') {
      msg = value
    }
  }
  if (state === null) {
    return null
  }
  return {
    state,
    kind,
    msg,
    observedAt: nowMs
  }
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
