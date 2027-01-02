import {
  OSC_BEL,
  OSC_DCS_TMUX_PREFIX,
  OSC_ESC,
  parseOsc7501Payload,
  parseOscNotificationPayload,
  type TerminalOscCallbacks,
  unwrapTmuxDcsPassthrough
} from './terminal-osc-parse'

export type {
  Osc52ClipboardEvent,
  Osc7501State,
  Osc7501StatusEvent,
  Osc7577ResumeEvent,
  OscAttentionBucket,
  OscNotificationEvent,
  OscTitleEvent,
  TerminalOscCallbacks
} from './terminal-osc-parse'
export {
  osc7501StateToAttention,
  parseOsc7501Payload,
  parseOscNotificationPayload,
  unwrapTmuxDcsPassthrough
} from './terminal-osc-parse'

const MAX_OSC_BUFFER_BYTES = 256 * 1024

/**
 * Stateful streaming observer for OSC 7501 (Program Status), OSC 7577 (Program Resume),
 * and OSC 52 (Clipboard), safe across arbitrary chunk boundaries and tmux DCS passthrough.
 */
export class TerminalOscObserver {
  private readonly callbacks: TerminalOscCallbacks
  private pending = ''
  private inOsc = false
  private dcsPending = ''

  constructor(callbacks: TerminalOscCallbacks) {
    this.callbacks = callbacks
  }

  reset(): void {
    this.pending = ''
    this.inOsc = false
    this.dcsPending = ''
  }

  private dispatchOsc(oscPayload: string, nowMs: number): void {
    const sep = oscPayload.indexOf(';')
    if (sep <= 0) {
      return
    }
    const code = oscPayload.slice(0, sep)
    const body = oscPayload.slice(sep + 1)
    if (code === '7501') {
      const ev = parseOsc7501Payload(body, nowMs)
      if (ev && this.callbacks.onStatus) {
        this.callbacks.onStatus(ev)
      }
      return
    }
    if (code === '7577') {
      if (this.callbacks.onResume) {
        this.callbacks.onResume({ payload: body, observedAt: nowMs })
      }
      return
    }
    if (code === '52') {
      const secondSep = body.indexOf(';')
      if (secondSep === -1) {
        return
      }
      const selection = body.slice(0, secondSep)
      const data = body.slice(secondSep + 1)
      if (data.length === 0 || data === '?') {
        return
      }
      if (this.callbacks.onClipboard) {
        this.callbacks.onClipboard({ selection, base64: data, observedAt: nowMs })
      }
      return
    }
    if ((code === '0' || code === '2') && this.callbacks.onTitle) {
      const cleanedTitle = body.trim().slice(0, 256)
      if (cleanedTitle.length > 0) {
        this.callbacks.onTitle({
          code: code === '0' ? '0' : '2',
          title: cleanedTitle,
          observedAt: nowMs
        })
      }
      return
    }
    if ((code === '9' || code === '99' || code === '777') && this.callbacks.onNotification) {
      const notifyCode: '9' | '99' | '777' = code === '9' ? '9' : code === '99' ? '99' : '777'
      const ev = parseOscNotificationPayload(notifyCode, body, nowMs)
      if (ev) {
        this.callbacks.onNotification(ev)
      }
    }
  }

  private feedUnwrapped(chunk: string, nowMs: number): void {
    let i = 0
    while (i < chunk.length) {
      if (!this.inOsc) {
        const escIdx = chunk.indexOf(OSC_ESC, i)
        if (escIdx === -1) {
          return
        }
        if (escIdx + 1 >= chunk.length) {
          this.dcsPending = OSC_ESC
          return
        }
        if (chunk[escIdx + 1] === ']') {
          this.inOsc = true
          this.pending = ''
          i = escIdx + 2
          continue
        }
        i = escIdx + 1
        continue
      }

      const ch = chunk[i]
      if (ch === OSC_BEL) {
        const payload = this.pending
        this.pending = ''
        this.inOsc = false
        this.dispatchOsc(payload, nowMs)
        i += 1
        continue
      }
      if (ch === OSC_ESC) {
        if (i + 1 >= chunk.length) {
          this.pending += OSC_ESC
          i += 1
          continue
        }
        if (chunk[i + 1] === '\\') {
          const payload = this.pending
          this.pending = ''
          this.inOsc = false
          this.dispatchOsc(payload, nowMs)
          i += 2
          continue
        }
        this.pending = ''
        this.inOsc = false
        if (chunk[i + 1] === ']') {
          this.inOsc = true
          i += 2
        } else {
          i += 1
        }
        continue
      }

      if (this.pending.length === 0 && ch === '\\') {
        i += 1
        continue
      }
      if (this.pending.endsWith(OSC_ESC)) {
        if (ch === '\\') {
          const payload = this.pending.slice(0, -1)
          this.pending = ''
          this.inOsc = false
          this.dispatchOsc(payload, nowMs)
          i += 1
          continue
        }
        this.pending = ''
        this.inOsc = false
        if (ch === ']') {
          this.inOsc = true
        }
        i += 1
        continue
      }

      this.pending += ch
      if (this.pending.length > MAX_OSC_BUFFER_BYTES) {
        this.pending = ''
        this.inOsc = false
      }
      i += 1
    }
  }

  feed(rawChunk: string, nowMs: number = 0): void {
    if (rawChunk.length === 0) {
      return
    }
    let combined = this.dcsPending + rawChunk
    this.dcsPending = ''

    const dcsStart = combined.indexOf(OSC_DCS_TMUX_PREFIX)
    if (dcsStart !== -1) {
      let cursor = dcsStart + OSC_DCS_TMUX_PREFIX.length
      let foundEnd = false
      while (cursor < combined.length) {
        if (combined[cursor] === OSC_ESC && cursor + 1 < combined.length) {
          if (combined[cursor + 1] === OSC_ESC) {
            cursor += 2
            continue
          }
          if (combined[cursor + 1] === '\\') {
            foundEnd = true
            break
          }
        }
        cursor += 1
      }
      if (!foundEnd) {
        const before = combined.slice(0, dcsStart)
        if (before.length > 0) {
          this.feedUnwrapped(before, nowMs)
        }
        const tail = combined.slice(dcsStart)
        if (tail.length <= MAX_OSC_BUFFER_BYTES) {
          this.dcsPending = tail
        }
        return
      }
      combined = unwrapTmuxDcsPassthrough(combined)
    }

    const maxPrefixLen = Math.min(OSC_DCS_TMUX_PREFIX.length - 1, combined.length)
    for (let len = maxPrefixLen; len >= 1; len--) {
      if (OSC_DCS_TMUX_PREFIX.startsWith(combined.slice(combined.length - len))) {
        const head = combined.slice(0, combined.length - len)
        const tail = combined.slice(combined.length - len)
        if (head.length > 0) {
          this.feedUnwrapped(head, nowMs)
        }
        if (!this.inOsc || tail === OSC_ESC) {
          this.dcsPending = tail
          return
        }
        break
      }
    }

    this.feedUnwrapped(combined, nowMs)
  }
}
