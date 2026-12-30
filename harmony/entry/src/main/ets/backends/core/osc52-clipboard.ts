export const MAX_OSC52_BYTES = 65536
const MAX_OSC52_B64_CHARS = 90000
const BASE64_LOOKUP = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'

function decodeUtf8Strict(bytes: Uint8Array): string | null {
  let out = ''
  let i = 0
  while (i < bytes.length) {
    const b0 = bytes[i]
    if (b0 === 0x00) {
      return null
    }
    if (b0 < 0x80) {
      out += String.fromCharCode(b0)
      i += 1
      continue
    }
    if ((b0 & 0xe0) === 0xc0 && i + 1 < bytes.length) {
      const b1 = bytes[i + 1]
      if ((b1 & 0xc0) === 0x80) {
        out += String.fromCharCode(((b0 & 0x1f) << 6) | (b1 & 0x3f))
        i += 2
        continue
      }
    }
    if ((b0 & 0xf0) === 0xe0 && i + 2 < bytes.length) {
      const b1 = bytes[i + 1]
      const b2 = bytes[i + 2]
      if ((b1 & 0xc0) === 0x80 && (b2 & 0xc0) === 0x80) {
        out += String.fromCharCode(((b0 & 0x0f) << 12) | ((b1 & 0x3f) << 6) | (b2 & 0x3f))
        i += 3
        continue
      }
    }
    if ((b0 & 0xf8) === 0xf0 && i + 3 < bytes.length) {
      const b1 = bytes[i + 1]
      const b2 = bytes[i + 2]
      const b3 = bytes[i + 3]
      if ((b1 & 0xc0) === 0x80 && (b2 & 0xc0) === 0x80 && (b3 & 0xc0) === 0x80) {
        const cp =
          (((b0 & 0x07) << 18) | ((b1 & 0x3f) << 12) | ((b2 & 0x3f) << 6) | (b3 & 0x3f)) - 0x10000
        if (cp < 0 || cp > 0xfffff) {
          return null
        }
        out += String.fromCharCode(0xd800 + (cp >> 10), 0xdc00 + (cp & 0x3ff))
        i += 4
        continue
      }
    }
    return null
  }
  return out
}

/**
 * Decodes an OSC 52 write payload (base64 -> UTF-8) with strict privacy and size guards.
 * Rejects clipboard read queries ('?'), invalid base64, NUL bytes, and payloads over 64 KiB.
 */
export function decodeOsc52ClipboardText(base64Payload: string): string | null {
  const compact = base64Payload.replace(/\s+/g, '')
  if (compact.length === 0 || compact === '?' || compact.length > MAX_OSC52_B64_CHARS) {
    return null
  }
  if (compact.length % 4 !== 0) {
    return null
  }
  const bytes: number[] = []
  for (let i = 0; i < compact.length; i += 4) {
    const c0 = compact[i]
    const c1 = compact[i + 1]
    const c2 = compact[i + 2]
    const c3 = compact[i + 3]
    const v0 = BASE64_LOOKUP.indexOf(c0)
    const v1 = BASE64_LOOKUP.indexOf(c1)
    if (v0 === -1 || v1 === -1) {
      return null
    }
    const pad2 = c2 === '='
    const pad3 = c3 === '='
    if (pad2 && !pad3) {
      return null
    }
    if ((pad2 || pad3) && i + 4 !== compact.length) {
      return null
    }
    const v2 = pad2 ? 0 : BASE64_LOOKUP.indexOf(c2)
    const v3 = pad3 ? 0 : BASE64_LOOKUP.indexOf(c3)
    if (v2 === -1 || v3 === -1) {
      return null
    }
    const triplet = (v0 << 18) | (v1 << 12) | (v2 << 6) | v3
    bytes.push((triplet >> 16) & 0xff)
    if (!pad2) {
      bytes.push((triplet >> 8) & 0xff)
    }
    if (!pad3) {
      bytes.push(triplet & 0xff)
    }
    if (bytes.length > MAX_OSC52_BYTES) {
      return null
    }
  }
  return decodeUtf8Strict(new Uint8Array(bytes))
}
