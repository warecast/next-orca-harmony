const GHOSTSNP_MAGIC = 'GHOSTSNP'
const ESC_APC_START = '\x1b_rex1;'
const ESC_ST = '\x1b\\'

export type RexApcEvent = {
  kind: 'resize' | 'theme' | 'child_exited' | 'unknown'
  rawJson: string
}

export type RexFilterResult = {
  text: string
  apcEvents: RexApcEvent[]
}

function classifyApcJson(rawJson: string): RexApcEvent {
  let kind: RexApcEvent['kind'] = 'unknown'
  if (rawJson.includes('"resize"')) {
    kind = 'resize'
  } else if (rawJson.includes('"theme"')) {
    kind = 'theme'
  } else if (rawJson.includes('"child_exited"')) {
    kind = 'child_exited'
  }
  return { kind, rawJson }
}

/**
 * Strips the initial Ghostty GHOSTSNP binary snapshot (up to the first nonce-verified
 * Rex APC frame) and strips/parses subsequent `ESC _ rex1;<nonce>;<json> ESC \` control frames.
 */
export class RexTerminalStreamFilter {
  private readonly nonce: string
  private awaitingSnapshotEnd: boolean
  private pending: string = ''

  constructor(channelNonce: string, expectInitialSnapshot: boolean = true) {
    this.nonce = channelNonce
    this.awaitingSnapshotEnd = expectInitialSnapshot
  }

  feed(chunk: string): RexFilterResult {
    const events: RexApcEvent[] = []
    if (chunk.length === 0) {
      return { text: '', apcEvents: events }
    }
    let buf = this.pending + chunk
    this.pending = ''
    let out = ''
    const expectedPrefix = `${ESC_APC_START}${this.nonce};`

    if (this.awaitingSnapshotEnd) {
      const markerIdx = buf.indexOf(expectedPrefix)
      if (markerIdx !== -1) {
        const stIdx = buf.indexOf(ESC_ST, markerIdx + expectedPrefix.length)
        if (stIdx !== -1) {
          events.push(classifyApcJson(buf.slice(markerIdx + expectedPrefix.length, stIdx)))
          this.awaitingSnapshotEnd = false
          buf = buf.slice(stIdx + ESC_ST.length)
        } else {
          this.pending = buf.slice(markerIdx)
          return { text: '', apcEvents: events }
        }
      } else if (buf.startsWith(GHOSTSNP_MAGIC) || buf.length < expectedPrefix.length) {
        const tailKeep = Math.min(buf.length, expectedPrefix.length + 16)
        this.pending = buf.slice(buf.length - tailKeep)
        return { text: '', apcEvents: events }
      } else {
        this.awaitingSnapshotEnd = false
      }
    }

    let cursor = 0
    while (cursor < buf.length) {
      const start = buf.indexOf(ESC_APC_START, cursor)
      if (start === -1) {
        const partialIdx = buf.lastIndexOf('\x1b')
        if (partialIdx >= cursor && buf.length - partialIdx < ESC_APC_START.length) {
          out += buf.slice(cursor, partialIdx)
          this.pending = buf.slice(partialIdx)
        } else {
          out += buf.slice(cursor)
        }
        break
      }
      out += buf.slice(cursor, start)
      const stIdx = buf.indexOf(ESC_ST, start + ESC_APC_START.length)
      if (stIdx === -1) {
        this.pending = buf.slice(start)
        break
      }
      if (buf.startsWith(expectedPrefix, start)) {
        const jsonPart = buf.slice(start + expectedPrefix.length, stIdx)
        events.push(classifyApcJson(jsonPart))
      } else {
        out += buf.slice(start, stIdx + ESC_ST.length)
      }
      cursor = stIdx + ESC_ST.length
    }
    return { text: out, apcEvents: events }
  }
}
