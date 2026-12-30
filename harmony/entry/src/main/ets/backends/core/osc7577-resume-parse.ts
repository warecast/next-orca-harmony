import { decodeOsc52ClipboardText } from './osc52-clipboard'

const MAX_OSC7577_BYTES = 4096
const MAX_OSC7577_FIELD_BYTES = 2048
const B64_CANDIDATE_RE = /^[A-Za-z0-9+/]+={0,2}$/

export type Osc7577ResumeRecord = {
  pid: number
  time: string
  argv: string[]
  cwd: string
  mac: string
  clear: boolean
  raw: string
  observedAt: number
}

function hasControlChar(text: string): boolean {
  for (let i = 0; i < text.length; i++) {
    const code = text.charCodeAt(i)
    if (code <= 0x1f || code === 0x7f) {
      return true
    }
  }
  return false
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

function decodeField(raw: string, preferBase64: boolean): string | null {
  if (raw.length === 0) {
    return ''
  }
  if (preferBase64 && B64_CANDIDATE_RE.test(raw) && raw.length % 4 === 0) {
    const decoded = decodeOsc52ClipboardText(raw)
    if (decoded !== null && !hasControlChar(decoded)) {
      return utf8ByteLength(decoded) <= MAX_OSC7577_FIELD_BYTES ? decoded : null
    }
  }
  if (hasControlChar(raw) || utf8ByteLength(raw) > MAX_OSC7577_FIELD_BYTES) {
    return null
  }
  return raw
}

function decodeArgv(raw: string, preferBase64: boolean): string[] {
  if (raw.length === 0) {
    return []
  }
  const text = decodeField(raw, preferBase64) ?? ''
  if (text.length > 0) {
    if (text.startsWith('[')) {
      try {
        // oxlint-disable-next-line typescript/consistent-type-assertions -- SAFETY: guarded by Array.isArray and typeof element checks
        const parsed = JSON.parse(text) as string[] | null
        if (Array.isArray(parsed)) {
          const out: string[] = []
          for (let i = 0; i < parsed.length; i++) {
            if (typeof parsed[i] === 'string' && !hasControlChar(parsed[i])) {
              out.push(parsed[i])
            }
          }
          return out
        }
      } catch {
        // Fall through to raw string entry
      }
    }
    return [text]
  }
  if (preferBase64 && B64_CANDIDATE_RE.test(raw) && raw.length % 4 === 0) {
    return []
  }
  return hasControlChar(raw) ? [] : [raw]
}

/**
 * Parses an OSC 7577 Program Resume payload with the 4096-byte safety cap.
 * Splits colons only before `<key>=` so RFC 3339 timestamps stay intact.
 * Records with missing/untrusted MAC must never be auto-executed.
 */
export function parseOsc7577Payload(body: string, nowMs: number = 0): Osc7577ResumeRecord | null {
  const trimmed = body.trim()
  if (trimmed.length === 0 || utf8ByteLength(trimmed) > MAX_OSC7577_BYTES) {
    return null
  }
  const usesLegacySemicolon = trimmed.includes(';')
  const preferBase64 = !usesLegacySemicolon
  const parts = usesLegacySemicolon
    ? trimmed.split(';')
    : trimmed.split(/:(?=[A-Za-z_][A-Za-z0-9_]{0,15}=)/)
  let pid = 0
  let time = ''
  let argv: string[] = []
  let cwd = ''
  let mac = ''
  let clear = false
  let sawField = false

  for (let i = 0; i < parts.length; i++) {
    const part = parts[i]
    const eqIdx = part.indexOf('=')
    if (eqIdx <= 0) {
      continue
    }
    const key = part.slice(0, eqIdx).trim().toLowerCase()
    if (key.length > 16) {
      continue
    }
    const value = part.slice(eqIdx + 1)
    if (key === 'pid' && /^\d+$/.test(value.trim())) {
      pid = Number.parseInt(value.trim(), 10)
      sawField = true
    } else if (key === 'time') {
      time = value.trim()
      sawField = true
    } else if (key === 'argv') {
      argv = decodeArgv(value, preferBase64)
      sawField = true
    } else if (key === 'cwd') {
      const decoded = decodeField(value, preferBase64)
      if (decoded === null) {
        return null
      }
      cwd = decoded
      sawField = true
    } else if (key === 'mac') {
      mac = value.trim()
      sawField = true
    } else if (key === 'clear') {
      const norm = value.trim().toLowerCase()
      clear = norm === '1' || norm === 'true'
      sawField = true
    }
  }
  if (!sawField) {
    return null
  }
  return {
    pid,
    time,
    argv,
    cwd,
    mac,
    clear,
    raw: trimmed,
    observedAt: nowMs
  }
}
